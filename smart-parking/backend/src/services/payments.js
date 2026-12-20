import { AppError } from '../errors.js';
import { notify } from './notifications.js';
import { colOf, rec, recs, docId, runTx, dhakaDay, readVia } from '../store.js';

export const METHODS = ['bkash', 'nagad', 'card'];

// Data model: payments/{id}, receipts/{bookingId}, counters/{receipt_seq | stats | day_YYYYMMDD}.
export function createPayments({ db, config, provider }) {
  const col = colOf(db);
  const METHOD_LABEL = { bkash: 'bKash', nagad: 'Nagad', card: 'Card' };

  // Marks a payment as paid, closes the booking, and issues the receipt. Safe to call twice.
  async function settle(tx, paymentId, { providerRef, amount } = {}) {
    const pref = col('payments').doc(docId(paymentId, 'not_found', 'Payment not found.'));
    const p = rec(await tx.get(pref));
    if (!p) throw new AppError(404, 'not_found', 'Payment not found.');
    if (p.status === 'succeeded') return p;

    const bref = col('bookings').doc(p.booking_id);
    const b = rec(await tx.get(bref));
    const now = new Date();
    const day = dhakaDay(now);
    const user = rec(await tx.get(col('users').doc(b.user_id)));
    const seq = await tx.get(col('counters').doc('receipt_seq'));
    const stats = await tx.get(col('counters').doc('stats'));
    const daily = await tx.get(col('counters').doc('day_' + day));

    if (b.paid_at) {
      tx.update(pref, { status: 'failed', failure_reason: 'Booking was already paid (needs refund)' });
      return { ...p, status: 'failed' };
    }
    if (amount !== undefined && amount !== p.amount) {
      tx.update(pref, { status: 'failed', failure_reason: 'Amount mismatch' });
      return { ...p, status: 'failed' };
    }

    const kind = b.checked_in_at ? 'parking' : 'cancellation_fee';
    const parkedSeconds = b.checked_in_at && b.checked_out_at ? (b.checked_out_at - b.checked_in_at) / 1000 : null;
    const ref = providerRef ?? p.provider_ref ?? null;
    const n = (seq.exists ? seq.data().n : 0) + 1;
    const receiptNo = `SP-${day}-${String(n).padStart(6, '0')}`;
    const data = {
      kind, lot: b.lot_name, address: b.lot_address, slot: b.slot_label,
      customer: user?.full_name ?? null, phone: user?.phone ?? null, plate: user?.plate_number ?? null,
      check_in: b.checked_in_at, check_out: b.checked_out_at,
      parked_minutes: parkedSeconds === null ? null : Math.round(parkedSeconds / 60),
      rate_per_block: b.rate_per_block, block_minutes: b.block_minutes,
      method: p.method, method_label: METHOD_LABEL[p.method], transaction_ref: ref,
      amount: p.amount, currency: 'BDT',
    };

    tx.update(pref, { status: 'succeeded', paid_at: now, provider_ref: ref, receipt_no: receiptNo });
    tx.update(bref, { paid_at: now, ...(b.status === 'checked_out' ? { status: 'completed' } : {}) });
    tx.set(col('receipts').doc(b.id), { receipt_no: receiptNo, booking_id: b.id, payment_id: p.id, user_id: b.user_id, data, issued_at: now });
    tx.set(col('counters').doc('receipt_seq'), { n });
    tx.set(col('counters').doc('stats'), {
      revenue_total: (stats.exists ? stats.data().revenue_total : 0) + p.amount,
      payments_ok: (stats.exists ? stats.data().payments_ok : 0) + 1,
    });
    tx.set(col('counters').doc('day_' + day), { revenue: (daily.exists ? daily.data().revenue : 0) + p.amount });
    notify(db, tx, b.user_id, b.id, 'payment_received', 'Payment received',
      `Tk ${p.amount} paid by ${METHOD_LABEL[p.method]}. Receipt ${receiptNo}.`);
    return { ...p, status: 'succeeded' };
  }

  async function receiptFor(r, userId, bookingId) {
    const x = rec(await readVia(r, col('receipts').doc(docId(bookingId))));
    if (!x || x.user_id !== userId) return null;
    return { receipt_no: x.receipt_no, issued_at: x.issued_at, data: x.data };
  }

  async function usersById(ids) {
    const out = new Map();
    const uniq = [...new Set(ids)];
    if (uniq.length) for (const s of await db.getAll(...uniq.map((u) => col('users').doc(u)))) if (s.exists) out.set(s.id, rec(s));
    return out;
  }

  return {
    // Step 1: record the attempt. Step 2: ask the provider (outside any transaction). Step 3: settle or fail.
    async pay(user, body) {
      if (!METHODS.includes(body?.method)) throw new AppError(400, 'invalid_method', 'method must be bkash, nagad or card.');
      if (typeof body.booking_id !== 'string') throw new AppError(400, 'invalid_booking', 'booking_id is required.');
      const bookingId = docId(body.booking_id, 'not_found', 'Booking not found.');

      const { payment, booking, lot } = await runTx(db, async (tx) => {
        const b = rec(await tx.get(col('bookings').doc(bookingId)));
        const receipt = await receiptFor(tx, user.id, bookingId);
        const attempts = recs(await tx.get(col('payments').where('booking_id', '==', bookingId)));
        if (!b || b.user_id !== user.id) throw new AppError(404, 'not_found', 'Booking not found.');
        if (b.paid_at) throw new AppError(409, 'already_paid', 'This booking is already paid.', { receipt_no: receipt?.receipt_no });
        if (b.amount_due <= 0 || !['checked_out', 'no_show', 'cancelled_late'].includes(b.status)) {
          throw new AppError(409, 'nothing_due', 'There is nothing to pay for this booking yet.');
        }
        // One attempt at a time: a second tap (or a second device) while a payment is in flight is refused,
        // so a customer is never sent to two gateway pages for the same bill.
        if (attempts.some((a) => a.status === 'pending' && Date.now() - a.created_at.getTime() < 120000)) {
          throw new AppError(409, 'payment_in_progress', 'A payment for this booking is already in progress.');
        }
        const pref = col('payments').doc();
        const now = new Date();
        const data = {
          booking_id: b.id, user_id: user.id, amount: b.amount_due, method: body.method, provider: provider.name,
          provider_ref: null, status: 'pending', failure_reason: null, lot_name: b.lot_name, receipt_no: null,
          created_at: now, paid_at: null,
        };
        tx.set(pref, data);
        // Writing the booking makes two simultaneous payment attempts for it collide, so only one goes through.
        tx.update(col('bookings').doc(b.id), { last_payment_attempt_at: now });
        return { payment: { id: pref.id, ...data }, booking: b, lot: { name: b.lot_name } };
      });

      let result;
      try {
        result = await provider.initiate({ payment, booking, user, lot, simulate: config.production ? undefined : body.simulate });
      } catch (e) {
        result = { status: 'failed', reason: 'Payment provider unreachable' };
        console.error('[payments] provider error', e);
      }

      if (result.status === 'succeeded') {
        const settled = await runTx(db, (tx) => settle(tx, payment.id, { providerRef: result.providerRef }));
        if (settled.status !== 'succeeded') {
          throw new AppError(409, 'already_paid', 'This booking was already paid.');
        }
        return { status: 'succeeded', payment_id: payment.id, receipt: await receiptFor(db, user.id, booking.id) };
      }
      if (result.status === 'redirect') {
        await col('payments').doc(payment.id).update({ provider_ref: result.providerRef ?? null });
        return { status: 'redirect', payment_id: payment.id, redirect_url: result.url };
      }
      await col('payments').doc(payment.id).update({ status: 'failed', failure_reason: result.reason ?? 'Payment failed' });
      throw new AppError(402, 'payment_failed', (result.reason ?? 'Payment failed') + '. You have not been charged. Try again.', { payment_id: payment.id });
    },

    // Gateway calls (IPN and browser return). Never trusts the body: asks the gateway to confirm.
    async handleGatewayCallback(body) {
      const v = await provider.verifyIpn(body);
      if (!v.ok || !v.tranId) return { ok: false };
      if (v.currency && v.currency !== 'BDT') return { ok: false };
      const p = await runTx(db, (tx) => settle(tx, v.tranId, { providerRef: v.providerRef, amount: Number.isFinite(v.amount) ? Math.round(v.amount) : undefined }));
      return { ok: p.status === 'succeeded' };
    },

    async status(userId, paymentId) {
      const p = rec(await col('payments').doc(docId(paymentId, 'not_found', 'Payment not found.')).get());
      if (!p || p.user_id !== userId) throw new AppError(404, 'not_found', 'Payment not found.');
      return {
        id: p.id, booking_id: p.booking_id, amount: p.amount, method: p.method, status: p.status, failure_reason: p.failure_reason,
        receipt: p.status === 'succeeded' ? await receiptFor(db, userId, p.booking_id) : null,
      };
    },

    async receipt(userId, bookingId) {
      const r = await receiptFor(db, userId, bookingId);
      if (!r) throw new AppError(404, 'not_found', 'No receipt for this booking yet.');
      return r;
    },

    async adminList({ limit = 100 } = {}) {
      const rows = recs(await col('payments').orderBy('created_at', 'desc').limit(Math.min(Number(limit) || 100, 500)).get());
      const users = await usersById(rows.map((p) => p.user_id));
      return rows.map((p) => ({
        id: p.id, amount: p.amount, method: p.method, provider: p.provider, status: p.status, failure_reason: p.failure_reason,
        created_at: p.created_at, paid_at: p.paid_at, receipt_no: p.receipt_no ?? null,
        full_name: users.get(p.user_id)?.full_name ?? null, phone: users.get(p.user_id)?.phone ?? null, lot_name: p.lot_name ?? null,
      }));
    },

    async adminStats() {
      const [s, d] = await Promise.all([col('counters').doc('stats').get(), col('counters').doc('day_' + dhakaDay()).get()]);
      return {
        revenue_today: d.exists ? d.data().revenue : 0,
        revenue_total: s.exists ? s.data().revenue_total : 0,
        payments_ok: s.exists ? s.data().payments_ok : 0,
      };
    },
  };
}
