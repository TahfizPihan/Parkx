import { AppError } from '../errors.js';
import { billAmount, billBlocks } from '../billing.js';
import { haversineM } from '../util.js';
import { colOf, rec, recs, docId, runTx, readVia } from '../store.js';
import { notify } from './notifications.js';

const taka = (n) => `Tk ${n}`;

// Data model (all under smartparking/v1):
//   bookings/{id}        the booking, with a copy of lot and slot details taken when it was made
//   slot_holds/{slotId}  exists only while a booking is held or active: this is what makes a slot "taken"
//   open_bookings/{uid}  exists only while that user has a held or active booking (one per user)
// Creating a booking runs in one transaction that also writes the lot document, so competing
// requests for the same lot are serialised; the hold and open_booking documents are a second guard.

// A slot is taken when its booking is active, or held and the hold has not expired yet.
export const isTaken = (h, now = Date.now()) => h.status === 'active' || (h.status === 'held' && h.hold_expires_at.getTime() > now);

// Queues the writes that close every expired hold in `holds` (inside transaction `tx`). Returns how many.
//  instant -> 'expired' (no charge); prebook -> 'no_show' (cancellation fee due)
export function planExpiry(db, tx, holds, config, { keepHoldFor = null, now = new Date() } = {}) {
  const col = colOf(db);
  let n = 0;
  for (const h of holds) {
    if (h.status !== 'held' || h.hold_expires_at.getTime() > now.getTime()) continue;
    const instant = h.type === 'instant';
    const fee = instant ? 0 : config.parking.cancelFee;
    tx.update(col('bookings').doc(h.booking_id), { status: instant ? 'expired' : 'no_show', amount_due: fee, closed_at: now });
    if (h.id !== keepHoldFor) tx.delete(col('slot_holds').doc(h.id));
    tx.delete(col('open_bookings').doc(h.user_id));
    if (instant) {
      notify(db, tx, h.user_id, h.booking_id, 'booking_expired', 'Booking expired',
        'You did not arrive within 15 minutes, so your slot was released. You have not been charged.');
    } else {
      notify(db, tx, h.user_id, h.booking_id, 'booking_no_show', 'Booking expired',
        `You did not arrive in time. A ${taka(fee)} cancellation fee is due before your next booking.`);
    }
    n++;
  }
  return n;
}

// Closes holds whose arrival window has passed. Scope: { userId } | { lotId } | nothing = everything.
// Safe to call any time, from any request or from the job.
export async function expireDue(db, config, { userId, lotId } = {}) {
  const col = colOf(db);
  return runTx(db, async (tx) => {
    let holds;
    if (userId) {
      const open = await tx.get(col('open_bookings').doc(userId));
      if (!open.exists) return 0;
      const b = await tx.get(col('bookings').doc(open.data().booking_id));
      if (!b.exists) return 0;
      const h = await tx.get(col('slot_holds').doc(b.data().slot_id));
      holds = h.exists ? [rec(h)] : [];
    } else if (lotId) {
      holds = recs(await tx.get(col('slot_holds').where('lot_id', '==', lotId)));
    } else {
      holds = recs(await tx.get(col('slot_holds')));
    }
    return planExpiry(db, tx, holds, config);
  });
}

// "Your slot is released in 5 minutes" reminder, sent once per booking.
export async function warnExpiring(db) {
  const col = colOf(db);
  return runTx(db, async (tx) => {
    const holds = recs(await tx.get(col('slot_holds')));
    const now = Date.now();
    let n = 0;
    for (const h of holds) {
      const left = h.hold_expires_at.getTime() - now;
      if (h.status !== 'held' || h.warned || left <= 0 || left > 5 * 60000) continue;
      tx.update(col('slot_holds').doc(h.id), { warned: true });
      tx.update(col('bookings').doc(h.booking_id), { warned_at: new Date() });
      notify(db, tx, h.user_id, h.booking_id, 'hold_expiring', 'Your slot is about to be released',
        'Less than 5 minutes left to arrive and check in.');
      n++;
    }
    return n;
  });
}

export function createBookings({ db, config }) {
  const P = config.parking;
  const col = colOf(db);

  function present(b, now = Date.now()) {
    const out = {
      id: b.id, type: b.type, status: b.status,
      lot: { id: b.lot_id, name: b.lot_name, address: b.lot_address, lat: b.lot_lat, lng: b.lot_lng },
      slot: b.slot_label,
      arrival_time: b.arrival_time, hold_expires_at: b.hold_expires_at,
      checked_in_at: b.checked_in_at, checked_out_at: b.checked_out_at,
      rate_per_block: b.rate_per_block, block_minutes: b.block_minutes,
      amount_due: b.amount_due, paid: b.paid_at !== null, created_at: b.created_at,
      server_time: new Date(now).toISOString(),
    };
    if (b.status === 'held') out.hold_seconds_left = Math.max(0, Math.floor((b.hold_expires_at.getTime() - now) / 1000));
    if (b.status === 'active') {
      // Computed from the stored check-in time, so the meter survives app restarts and phone changes.
      const secs = Math.max(0, (now - b.checked_in_at.getTime()) / 1000);
      out.bill = {
        elapsed_seconds: Math.floor(secs),
        blocks: billBlocks(secs, b.block_minutes),
        amount: billAmount(secs, b.rate_per_block, b.block_minutes),
      };
    }
    return out;
  }

  // Reads a booking through `r` (the database or a transaction); it must belong to this user.
  async function load(r, userId, id) {
    const b = rec(await readVia(r, col('bookings').doc(docId(id, 'not_found', 'Booking not found.'))));
    if (!b || b.user_id !== userId) throw new AppError(404, 'not_found', 'Booking not found.');
    return b;
  }

  const mine = async (r, userId) => recs(await readVia(r, col('bookings').where('user_id', '==', userId)));
  const owes = (b) => b.amount_due > 0 && b.paid_at === null && ['checked_out', 'no_show', 'cancelled_late'].includes(b.status);
  const releaseSlot = (tx, b) => {
    tx.delete(col('slot_holds').doc(b.slot_id));
    tx.delete(col('open_bookings').doc(b.user_id));
  };

  const self = {
    // Auto-allocates and locks one free slot.
    async create(user, body) {
      const type = body?.type;
      if (type !== 'instant' && type !== 'prebook') throw new AppError(400, 'invalid_type', 'type must be "instant" or "prebook".');
      if (typeof body.lot_id !== 'string') throw new AppError(400, 'invalid_lot', 'lot_id is required.');
      const lotId = docId(body.lot_id, 'lot_not_found', 'This parking lot is not available.');

      await expireDue(db, config, { userId: user.id }); // an old unpaid no-show fee must count as a due below

      const id = await runTx(db, async (tx) => {
        // ---- all reads first (Firestore requires it) ----
        const lot = rec(await tx.get(col('parking_lots').doc(lotId)));
        const open = await tx.get(col('open_bookings').doc(user.id));
        const history = await mine(tx, user.id);
        const holds = recs(await tx.get(col('slot_holds').where('lot_id', '==', lotId)));
        const slots = recs(await tx.get(col('slots').where('lot_id', '==', lotId)));

        if (!lot || !lot.is_active) throw new AppError(404, 'lot_not_found', 'This parking lot is not available.');
        const dues = history.filter(owes).reduce((s, b) => s + b.amount_due, 0);
        if (dues > 0) throw new AppError(402, 'dues_outstanding', `Please pay your outstanding ${taka(dues)} first.`, { amount_due: dues });
        if (open.exists) throw new AppError(409, 'already_booked', 'You already have a booking in progress.', { booking_id: open.data().booking_id });

        let arrival = new Date(); // now (instant)
        if (type === 'prebook') {
          const t = new Date(body.arrival_time);
          const mins = (t.getTime() - Date.now()) / 60000;
          if (Number.isNaN(t.getTime()) || mins < P.prebookMinMinutesAhead || mins > P.prebookMaxMinutesAhead) {
            throw new AppError(400, 'invalid_arrival_time',
              `Choose an arrival time between ${P.prebookMinMinutesAhead} minutes and ${P.prebookMaxMinutesAhead / 60} hours from now.`);
          }
          arrival = t;
        }

        const holdBySlot = new Map(holds.map((h) => [h.id, h]));
        const slot = slots.filter((s) => s.is_active).sort((a, b) => a.seq - b.seq)
          .find((s) => !holdBySlot.has(s.id) || !isTaken(holdBySlot.get(s.id)));
        if (!slot) throw new AppError(409, 'lot_full', 'No free slots right now at this lot.');

        // ---- writes ----
        planExpiry(db, tx, holds, config, { keepHoldFor: slot.id }); // stale holds in this lot are closed too
        const bref = col('bookings').doc();
        const now = new Date();
        const hold_expires_at = new Date(arrival.getTime() + P.holdMinutes * 60000);
        tx.set(bref, {
          user_id: user.id, lot_id: lot.id, slot_id: slot.id, slot_label: slot.label,
          lot_name: lot.name, lot_address: lot.address, lot_lat: lot.lat, lot_lng: lot.lng,
          type, status: 'held', arrival_time: arrival, hold_expires_at,
          rate_per_block: lot.rate_per_block, block_minutes: lot.block_minutes,
          checked_in_at: null, checked_out_at: null, closed_at: null, amount_due: 0, paid_at: null, warned_at: null,
          last_payment_attempt_at: null, created_at: now,
        });
        tx.set(col('slot_holds').doc(slot.id), {
          lot_id: lot.id, booking_id: bref.id, user_id: user.id, type, status: 'held',
          hold_expires_at, checked_in_at: null, warned: false, created_at: now,
        });
        tx.set(col('open_bookings').doc(user.id), { booking_id: bref.id, created_at: now });
        // Writing the lot document is what serialises two simultaneous bookings at the same lot.
        tx.update(col('parking_lots').doc(lot.id), { booking_seq: (lot.booking_seq ?? 0) + 1 });
        notify(db, tx, user.id, bref.id, 'booking_confirmed', 'Slot reserved',
          type === 'instant'
            ? `Slot ${slot.label} at ${lot.name} is yours. Arrive within ${P.holdMinutes} minutes and tap "I have arrived".`
            : `Slot ${slot.label} at ${lot.name} is reserved for your arrival. It is released ${P.holdMinutes} minutes after your chosen time.`);
        return bref.id;
      });
      return self.get(user.id, id);
    },

    async get(userId, id) {
      await expireDue(db, config, { userId });
      return present(await load(db, userId, id));
    },

    // The booking the app should show on its home screen (held or active), if any.
    async current(userId) {
      await expireDue(db, config, { userId });
      const open = await col('open_bookings').doc(userId).get();
      if (!open.exists) return null;
      const b = rec(await col('bookings').doc(open.data().booking_id).get());
      return b && ['held', 'active'].includes(b.status) ? present(b) : null;
    },

    async history(userId) {
      await expireDue(db, config, { userId });
      return (await mine(db, userId)).sort((a, b) => b.created_at - a.created_at).slice(0, 50).map((b) => present(b));
    },

    // Outstanding amounts (checkout bills and cancellation fees) the user still has to pay.
    async dues(userId) {
      await expireDue(db, config, { userId });
      return (await mine(db, userId)).filter(owes).sort((a, b) => a.created_at - b.created_at).map((b) => present(b));
    },

    async checkIn(userId, id, body) {
      await expireDue(db, config, { userId });
      return runTx(db, async (tx) => {
        const b = await load(tx, userId, id);
        const hold = await tx.get(col('slot_holds').doc(b.slot_id));
        if (b.status !== 'held') throw new AppError(409, 'not_held', b.status === 'expired' || b.status === 'no_show'
          ? 'Your arrival window has ended and the slot was released.' : 'This booking cannot be checked in.');
        const lat = Number(body?.lat), lng = Number(body?.lng);
        if (!Number.isFinite(lat) || !Number.isFinite(lng)) throw new AppError(400, 'location_required', 'Your location is needed to check in.');
        const dist = haversineM(lat, lng, b.lot_lat, b.lot_lng);
        if (dist > P.checkinRadiusM) {
          throw new AppError(422, 'too_far', `You are ${Math.round(dist)} m from the lot. Get within ${P.checkinRadiusM} m to check in.`, { distance_m: Math.round(dist) });
        }
        if (b.type === 'prebook' && b.arrival_time.getTime() - Date.now() > P.holdMinutes * 60000) {
          throw new AppError(409, 'too_early', `Check-in opens ${P.holdMinutes} minutes before your arrival time.`);
        }
        const now = new Date();
        tx.update(col('bookings').doc(id), { status: 'active', checked_in_at: now });
        if (hold.exists) tx.update(hold.ref, { status: 'active', checked_in_at: now });
        notify(db, tx, userId, id, 'checked_in', 'Parking started', `Your meter is running at ${taka(b.rate_per_block)} per ${b.block_minutes} minutes.`);
        return present({ ...b, status: 'active', checked_in_at: now });
      });
    },

    // Stops the meter, frees the slot, and leaves the bill to be paid.
    async checkout(userId, id) {
      return runTx(db, async (tx) => {
        const b = await load(tx, userId, id);
        if (b.status !== 'active') throw new AppError(409, 'not_active', 'This booking is not currently parked.');
        const now = new Date();
        const amount = billAmount((now.getTime() - b.checked_in_at.getTime()) / 1000, b.rate_per_block, b.block_minutes);
        tx.update(col('bookings').doc(id), { status: 'checked_out', checked_out_at: now, closed_at: now, amount_due: amount });
        releaseSlot(tx, b);
        return present({ ...b, status: 'checked_out', checked_out_at: now, closed_at: now, amount_due: amount });
      });
    },

    async cancel(userId, id) {
      await expireDue(db, config, { userId });
      return runTx(db, async (tx) => {
        const b = await load(tx, userId, id);
        if (b.status !== 'held') throw new AppError(409, 'not_cancellable', 'Only a reserved booking that you have not started can be cancelled.');
        const sinceCreated = (Date.now() - b.created_at.getTime()) / 60000;
        const minsToArrival = (b.arrival_time.getTime() - Date.now()) / 60000;
        const free = b.type === 'instant' || sinceCreated <= P.cancelGraceMinutes || minsToArrival >= P.freeCancelBeforeMinutes;
        const now = new Date();
        const patch = free ? { status: 'cancelled', closed_at: now } : { status: 'cancelled_late', closed_at: now, amount_due: P.cancelFee };
        tx.update(col('bookings').doc(id), patch);
        releaseSlot(tx, b);
        if (free) notify(db, tx, userId, id, 'booking_cancelled', 'Booking cancelled', 'Your booking was cancelled. You have not been charged.');
        else notify(db, tx, userId, id, 'booking_cancelled', 'Booking cancelled',
          `Cancelled less than ${P.freeCancelBeforeMinutes} minutes before arrival. A ${taka(P.cancelFee)} fee is due.`);
        return present({ ...b, ...patch });
      });
    },

    // Admin: all bookings, newest first.
    async adminList({ status, limit = 100 } = {}) {
      const n = Math.min(Number(limit) || 100, 500);
      let rows;
      if (status) {
        rows = recs(await col('bookings').where('status', '==', String(status)).get())
          .sort((a, b) => b.created_at - a.created_at).slice(0, n);
      } else {
        rows = recs(await col('bookings').orderBy('created_at', 'desc').limit(n).get());
      }
      const ids = [...new Set(rows.map((b) => b.user_id))];
      const users = new Map();
      if (ids.length) for (const s of await db.getAll(...ids.map((u) => col('users').doc(u)))) if (s.exists) users.set(s.id, rec(s));
      return rows.map((b) => {
        const u = users.get(b.user_id) ?? {};
        return {
          id: b.id, type: b.type, status: b.status, created_at: b.created_at, checked_in_at: b.checked_in_at,
          checked_out_at: b.checked_out_at, amount_due: b.amount_due, paid_at: b.paid_at,
          lot_name: b.lot_name, slot: b.slot_label, full_name: u.full_name ?? null, phone: u.phone ?? null, plate_number: u.plate_number ?? null,
        };
      });
    },
  };
  return self;
}
