import { AppError } from '../errors.js';
import { notify } from './notifications.js';

export const METHODS = ['bkash', 'nagad', 'card'];

export function createPayments({ db, config, provider }) {
  const METHOD_LABEL = { bkash: 'bKash', nagad: 'Nagad', card: 'Card' };

  // Marks a payment as paid, closes the booking, and issues the receipt. Safe to call twice.
  async function settle(q, paymentId, { providerRef, amount } = {}) {
    const { rows: [p] } = await q.query(`SELECT * FROM payments WHERE id=$1 FOR UPDATE`, [paymentId]);
    if (!p) throw new AppError(404, 'not_found', 'Payment not found.');
    if (p.status === 'succeeded') return p;

    const { rows: [b] } = await q.query(`SELECT * FROM bookings WHERE id=$1 FOR UPDATE`, [p.booking_id]);
    if (b.paid_at) {
      await q.query(`UPDATE payments SET status='failed', failure_reason='Booking was already paid (needs refund)' WHERE id=$1`, [p.id]);
      return { ...p, status: 'failed' };
    }
    if (amount !== undefined && amount !== p.amount) {
      await q.query(`UPDATE payments SET status='failed', failure_reason='Amount mismatch' WHERE id=$1`, [p.id]);
      return { ...p, status: 'failed' };
    }

    await q.query(`UPDATE payments SET status='succeeded', paid_at=now(), provider_ref=coalesce($2, provider_ref) WHERE id=$1`,
      [p.id, providerRef ?? null]);
    await q.query(`UPDATE bookings SET paid_at=now(), status = CASE WHEN status='checked_out' THEN 'completed' ELSE status END WHERE id=$1`, [b.id]);

    const { rows: [d] } = await q.query(
      `SELECT l.name AS lot_name, l.address AS lot_address, s.label AS slot, u.full_name, u.phone, u.plate_number,
              extract(epoch FROM (b.checked_out_at - b.checked_in_at))::float8 AS parked_seconds,
              pay.method, pay.provider_ref, pay.amount, nextval('receipt_seq') AS n,
              to_char(now() AT TIME ZONE 'Asia/Dhaka', 'YYYYMMDD') AS day
         FROM bookings b JOIN parking_lots l ON l.id=b.lot_id JOIN slots s ON s.id=b.slot_id
         JOIN users u ON u.id=b.user_id JOIN payments pay ON pay.id=$2
        WHERE b.id=$1`, [b.id, p.id]);
    const kind = b.checked_in_at ? 'parking' : 'cancellation_fee';
    const data = {
      kind, lot: d.lot_name, address: d.lot_address, slot: d.slot,
      customer: d.full_name, phone: d.phone, plate: d.plate_number,
      check_in: b.checked_in_at, check_out: b.checked_out_at,
      parked_minutes: d.parked_seconds === null ? null : Math.round(d.parked_seconds / 60),
      rate_per_block: b.rate_per_block, block_minutes: b.block_minutes,
      method: d.method, method_label: METHOD_LABEL[d.method], transaction_ref: d.provider_ref,
      amount: d.amount, currency: 'BDT',
    };
    const receiptNo = `SP-${d.day}-${String(d.n).padStart(6, '0')}`;
    await q.query(`INSERT INTO receipts (receipt_no, booking_id, payment_id, user_id, data) VALUES ($1,$2,$3,$4,$5)`,
      [receiptNo, b.id, p.id, b.user_id, JSON.stringify(data)]);
    await notify(q, b.user_id, b.id, 'payment_received', 'Payment received',
      `Tk ${d.amount} paid by ${METHOD_LABEL[d.method]}. Receipt ${receiptNo}.`);
    return { ...p, status: 'succeeded' };
  }

  async function receiptFor(q, userId, bookingId) {
    const { rows: [r] } = await q.query(
      `SELECT receipt_no, issued_at, data FROM receipts WHERE booking_id=$1 AND user_id=$2`, [bookingId, userId]);
    return r ?? null;
  }

  return {
    // Step 1: record the attempt. Step 2: ask the provider (outside any DB lock). Step 3: settle or fail.
    async pay(user, body) {
      if (!METHODS.includes(body?.method)) throw new AppError(400, 'invalid_method', 'method must be bkash, nagad or card.');
      if (typeof body.booking_id !== 'string') throw new AppError(400, 'invalid_booking', 'booking_id is required.');

      const { payment, booking, lot } = await db.tx(async (q) => {
        const { rows: [b] } = await q.query(`SELECT * FROM bookings WHERE id=$1 AND user_id=$2 FOR UPDATE`, [body.booking_id, user.id]);
        if (!b) throw new AppError(404, 'not_found', 'Booking not found.');
        if (b.paid_at) {
          const receipt = await receiptFor(q, user.id, b.id);
          throw new AppError(409, 'already_paid', 'This booking is already paid.', { receipt_no: receipt?.receipt_no });
        }
        if (b.amount_due <= 0 || !['checked_out', 'no_show', 'cancelled_late'].includes(b.status)) {
          throw new AppError(409, 'nothing_due', 'There is nothing to pay for this booking yet.');
        }
        // One attempt at a time: a second tap (or a second device) while a payment is in flight is refused,
        // so a customer is never sent to two gateway pages for the same bill.
        const { rows: [inflight] } = await q.query(
          `SELECT id FROM payments WHERE booking_id=$1 AND status='pending' AND created_at > now() - interval '2 minutes'`, [b.id]);
        if (inflight) throw new AppError(409, 'payment_in_progress', 'A payment for this booking is already in progress.');
        const { rows: [pay] } = await q.query(
          `INSERT INTO payments (booking_id, user_id, amount, method, provider, status)
           VALUES ($1,$2,$3,$4,$5,'pending') RETURNING *`, [b.id, user.id, b.amount_due, body.method, provider.name]);
        const { rows: [l] } = await q.query(`SELECT name FROM parking_lots WHERE id=$1`, [b.lot_id]);
        return { payment: pay, booking: b, lot: l };
      });

      let result;
      try {
        result = await provider.initiate({ payment, booking, user, lot, simulate: config.production ? undefined : body.simulate });
      } catch (e) {
        result = { status: 'failed', reason: 'Payment provider unreachable' };
        console.error('[payments] provider error', e);
      }

      if (result.status === 'succeeded') {
        const settled = await db.tx((q) => settle(q, payment.id, { providerRef: result.providerRef }));
        if (settled.status !== 'succeeded') {
          throw new AppError(409, 'already_paid', 'This booking was already paid.');
        }
        return { status: 'succeeded', payment_id: payment.id, receipt: await receiptFor(db, user.id, booking.id) };
      }
      if (result.status === 'redirect') {
        await db.query(`UPDATE payments SET provider_ref=$2 WHERE id=$1`, [payment.id, result.providerRef ?? null]);
        return { status: 'redirect', payment_id: payment.id, redirect_url: result.url };
      }
      await db.query(`UPDATE payments SET status='failed', failure_reason=$2 WHERE id=$1`, [payment.id, result.reason ?? 'Payment failed']);
      throw new AppError(402, 'payment_failed', (result.reason ?? 'Payment failed') + '. You have not been charged. Try again.', { payment_id: payment.id });
    },

    // Gateway calls (IPN and browser return). Never trusts the body: asks the gateway to confirm.
    async handleGatewayCallback(body) {
      const v = await provider.verifyIpn(body);
      if (!v.ok || !v.tranId) return { ok: false };
      if (v.currency && v.currency !== 'BDT') return { ok: false };
      const p = await db.tx((q) => settle(q, v.tranId, { providerRef: v.providerRef, amount: Number.isFinite(v.amount) ? Math.round(v.amount) : undefined }));
      return { ok: p.status === 'succeeded' };
    },

    async status(userId, paymentId) {
      const { rows: [p] } = await db.query(`SELECT id, booking_id, amount, method, status, failure_reason FROM payments WHERE id=$1 AND user_id=$2`, [paymentId, userId]);
      if (!p) throw new AppError(404, 'not_found', 'Payment not found.');
      return { ...p, receipt: p.status === 'succeeded' ? await receiptFor(db, userId, p.booking_id) : null };
    },

    async receipt(userId, bookingId) {
      const r = await receiptFor(db, userId, bookingId);
      if (!r) throw new AppError(404, 'not_found', 'No receipt for this booking yet.');
      return r;
    },

    async adminList({ limit = 100 } = {}) {
      const { rows } = await db.query(
        `SELECT p.id, p.amount, p.method, p.provider, p.status, p.failure_reason, p.created_at, p.paid_at,
                r.receipt_no, u.full_name, u.phone, l.name AS lot_name
           FROM payments p JOIN users u ON u.id=p.user_id JOIN bookings b ON b.id=p.booking_id JOIN parking_lots l ON l.id=b.lot_id
           LEFT JOIN receipts r ON r.payment_id=p.id ORDER BY p.created_at DESC LIMIT $1`, [Math.min(Number(limit) || 100, 500)]);
      return rows;
    },

    async adminStats() {
      const { rows: [r] } = await db.query(
        `SELECT coalesce(sum(amount) FILTER (WHERE status='succeeded' AND paid_at >= date_trunc('day', now() AT TIME ZONE 'Asia/Dhaka') AT TIME ZONE 'Asia/Dhaka'),0)::int AS revenue_today,
                coalesce(sum(amount) FILTER (WHERE status='succeeded'),0)::int AS revenue_total,
                count(*) FILTER (WHERE status='succeeded')::int AS payments_ok
           FROM payments`);
      return r;
    },
  };
}
