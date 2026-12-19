import { AppError } from '../errors.js';
import { billAmount, billBlocks } from '../billing.js';
import { haversineM } from '../util.js';
import { notify } from './notifications.js';

const taka = (n) => `Tk ${n}`;

// Closes every hold whose arrival window has passed. Safe to call any time, from any request or from the job.
//  instant  -> 'expired'  (no charge)
//  prebook  -> 'no_show'  (cancellation fee due)
export async function expireDue(q, config) {
  const fee = config.parking.cancelFee;
  const { rows } = await q.query(
    `UPDATE bookings SET
        status     = CASE WHEN type = 'instant' THEN 'expired' ELSE 'no_show' END,
        amount_due = CASE WHEN type = 'instant' THEN 0 ELSE $1::int END,
        closed_at  = now()
      WHERE status = 'held' AND hold_expires_at <= now()
      RETURNING id, user_id, type, amount_due`, [fee]);
  for (const b of rows) {
    if (b.type === 'instant') {
      await notify(q, b.user_id, b.id, 'booking_expired', 'Booking expired',
        'You did not arrive within 15 minutes, so your slot was released. You have not been charged.');
    } else {
      await notify(q, b.user_id, b.id, 'booking_no_show', 'Booking expired',
        `You did not arrive in time. A ${taka(b.amount_due)} cancellation fee is due before your next booking.`);
    }
  }
  return rows.length;
}

// "Your slot is released in 5 minutes" reminder, sent once per booking.
export async function warnExpiring(q) {
  const { rows } = await q.query(
    `UPDATE bookings SET warned_at = now()
      WHERE status='held' AND warned_at IS NULL
        AND hold_expires_at > now() AND hold_expires_at <= now() + interval '5 minutes'
      RETURNING id, user_id`);
  for (const b of rows) {
    await notify(q, b.user_id, b.id, 'hold_expiring', 'Your slot is about to be released',
      'Less than 5 minutes left to arrive and check in.');
  }
  return rows.length;
}

export function createBookings({ db, config }) {
  const P = config.parking;

  const VIEW = `
    SELECT b.*, l.name AS lot_name, l.address AS lot_address, l.lat AS lot_lat, l.lng AS lot_lng,
           s.label AS slot_label,
           extract(epoch FROM (now() - b.checked_in_at))::float8 AS elapsed_seconds,
           extract(epoch FROM (b.hold_expires_at - now()))::float8 AS hold_seconds_left
      FROM bookings b
      JOIN parking_lots l ON l.id = b.lot_id
      JOIN slots s ON s.id = b.slot_id`;

  function present(b) {
    const out = {
      id: b.id, type: b.type, status: b.status,
      lot: { id: b.lot_id, name: b.lot_name, address: b.lot_address, lat: b.lot_lat, lng: b.lot_lng },
      slot: b.slot_label,
      arrival_time: b.arrival_time, hold_expires_at: b.hold_expires_at,
      checked_in_at: b.checked_in_at, checked_out_at: b.checked_out_at,
      rate_per_block: b.rate_per_block, block_minutes: b.block_minutes,
      amount_due: b.amount_due, paid: b.paid_at !== null, created_at: b.created_at,
      server_time: new Date().toISOString(),
    };
    if (b.status === 'held') out.hold_seconds_left = Math.max(0, Math.floor(b.hold_seconds_left));
    if (b.status === 'active') {
      // Computed from the stored check-in time, so the meter survives app restarts and phone changes.
      const secs = Math.max(0, b.elapsed_seconds);
      out.bill = {
        elapsed_seconds: Math.floor(secs),
        blocks: billBlocks(secs, b.block_minutes),
        amount: billAmount(secs, b.rate_per_block, b.block_minutes),
      };
    }
    return out;
  }

  async function load(q, userId, id, lock = false) {
    const { rows: [b] } = await q.query(`${VIEW} WHERE b.id=$1 AND b.user_id=$2${lock ? ' FOR UPDATE OF b' : ''}`, [id, userId]);
    if (!b) throw new AppError(404, 'not_found', 'Booking not found.');
    return b;
  }

  return {
    // Auto-allocates and locks one free slot. The per-lot row lock serialises competing requests,
    // and the partial unique indexes in the schema are a second line of defence.
    async create(user, body) {
      const type = body?.type;
      if (type !== 'instant' && type !== 'prebook') throw new AppError(400, 'invalid_type', 'type must be "instant" or "prebook".');
      if (typeof body.lot_id !== 'string') throw new AppError(400, 'invalid_lot', 'lot_id is required.');

      let id;
      try {
      id = await db.tx(async (q) => {
        await expireDue(q, config);

        const { rows: [lot] } = await q.query(
          `SELECT * FROM parking_lots WHERE id=$1 AND is_active FOR UPDATE`, [body.lot_id]);
        if (!lot) throw new AppError(404, 'lot_not_found', 'This parking lot is not available.');

        const { rows: [dues] } = await q.query(
          `SELECT coalesce(sum(amount_due),0)::int AS total FROM bookings
            WHERE user_id=$1 AND amount_due > 0 AND paid_at IS NULL
              AND status IN ('checked_out','no_show','cancelled_late')`, [user.id]);
        if (dues.total > 0) throw new AppError(402, 'dues_outstanding', `Please pay your outstanding ${taka(dues.total)} first.`, { amount_due: dues.total });

        const { rows: [open] } = await q.query(
          `SELECT id FROM bookings WHERE user_id=$1 AND status IN ('held','active')`, [user.id]);
        if (open) throw new AppError(409, 'already_booked', 'You already have a booking in progress.', { booking_id: open.id });

        let arrival = null; // null = now (instant)
        if (type === 'prebook') {
          const t = new Date(body.arrival_time);
          const mins = (t.getTime() - Date.now()) / 60000;
          if (Number.isNaN(t.getTime()) || mins < P.prebookMinMinutesAhead || mins > P.prebookMaxMinutesAhead) {
            throw new AppError(400, 'invalid_arrival_time',
              `Choose an arrival time between ${P.prebookMinMinutesAhead} minutes and ${P.prebookMaxMinutesAhead / 60} hours from now.`);
          }
          arrival = t.toISOString();
        }

        const { rows: [slot] } = await q.query(
          `SELECT s.id FROM slots s
            WHERE s.lot_id=$1 AND s.is_active
              AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.slot_id=s.id
                    AND (b.status='active' OR (b.status='held' AND b.hold_expires_at > now())))
            ORDER BY s.seq LIMIT 1`, [lot.id]);
        if (!slot) throw new AppError(409, 'lot_full', 'No free slots right now at this lot.');

        const { rows: [b] } = await q.query(
          `INSERT INTO bookings (user_id, lot_id, slot_id, type, status, arrival_time, hold_expires_at, rate_per_block, block_minutes)
           VALUES ($1,$2,$3,$4,'held', coalesce($7::timestamptz, now()),
                   coalesce($7::timestamptz, now()) + make_interval(mins => $5), $6, $8)
           RETURNING id`,
          [user.id, lot.id, slot.id, type, P.holdMinutes, lot.rate_per_block, arrival, lot.block_minutes]);
        const v = await load(q, user.id, b.id);
        await notify(q, user.id, b.id, 'booking_confirmed', 'Slot reserved',
          type === 'instant'
            ? `Slot ${v.slot_label} at ${v.lot_name} is yours. Arrive within ${P.holdMinutes} minutes and tap "I have arrived".`
            : `Slot ${v.slot_label} at ${v.lot_name} is reserved for your arrival. It is released ${P.holdMinutes} minutes after your chosen time.`);
        return b.id;
      });
      } catch (e) {
        // Two simultaneous requests from the same user: the unique index lets only one through.
        if (e.code === '23505') throw new AppError(409, 'already_booked', 'You already have a booking in progress.');
        throw e;
      }
      return this.get(user.id, id);
    },

    async get(userId, id) {
      await expireDue(db, config);
      return present(await load(db, userId, id));
    },

    // The booking the app should show on its home screen (held or active), if any.
    async current(userId) {
      await expireDue(db, config);
      const { rows: [b] } = await db.query(`${VIEW} WHERE b.user_id=$1 AND b.status IN ('held','active') LIMIT 1`, [userId]);
      return b ? present(b) : null;
    },

    async history(userId) {
      await expireDue(db, config);
      const { rows } = await db.query(`${VIEW} WHERE b.user_id=$1 ORDER BY b.created_at DESC LIMIT 50`, [userId]);
      return rows.map(present);
    },

    // Outstanding amounts (checkout bills and cancellation fees) the user still has to pay.
    async dues(userId) {
      await expireDue(db, config);
      const { rows } = await db.query(
        `${VIEW} WHERE b.user_id=$1 AND b.amount_due > 0 AND b.paid_at IS NULL
           AND b.status IN ('checked_out','no_show','cancelled_late') ORDER BY b.created_at`, [userId]);
      return rows.map(present);
    },

    async checkIn(userId, id, body) {
      return db.tx(async (q) => {
        await expireDue(q, config);
        const b = await load(q, userId, id, true);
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
        await q.query(`UPDATE bookings SET status='active', checked_in_at=now() WHERE id=$1`, [id]);
        await notify(q, userId, id, 'checked_in', 'Parking started', `Your meter is running at ${taka(b.rate_per_block)} per ${b.block_minutes} minutes.`);
        return present(await load(q, userId, id));
      });
    },

    // Stops the meter, frees the slot, and leaves the bill to be paid.
    async checkout(userId, id) {
      return db.tx(async (q) => {
        const b = await load(q, userId, id, true);
        if (b.status !== 'active') throw new AppError(409, 'not_active', 'This booking is not currently parked.');
        const amount = billAmount(b.elapsed_seconds, b.rate_per_block, b.block_minutes);
        await q.query(
          `UPDATE bookings SET status='checked_out', checked_out_at=now(), closed_at=now(), amount_due=$2 WHERE id=$1`, [id, amount]);
        return present(await load(q, userId, id));
      });
    },

    async cancel(userId, id) {
      return db.tx(async (q) => {
        await expireDue(q, config);
        const b = await load(q, userId, id, true);
        if (b.status !== 'held') throw new AppError(409, 'not_cancellable', 'Only a reserved booking that you have not started can be cancelled.');
        const sinceCreated = (Date.now() - b.created_at.getTime()) / 60000;
        const minsToArrival = (b.arrival_time.getTime() - Date.now()) / 60000;
        const free = b.type === 'instant' || sinceCreated <= P.cancelGraceMinutes || minsToArrival >= P.freeCancelBeforeMinutes;
        if (free) {
          await q.query(`UPDATE bookings SET status='cancelled', closed_at=now() WHERE id=$1`, [id]);
          await notify(q, userId, id, 'booking_cancelled', 'Booking cancelled', 'Your booking was cancelled. You have not been charged.');
        } else {
          await q.query(`UPDATE bookings SET status='cancelled_late', closed_at=now(), amount_due=$2 WHERE id=$1`, [id, P.cancelFee]);
          await notify(q, userId, id, 'booking_cancelled', 'Booking cancelled',
            `Cancelled less than ${P.freeCancelBeforeMinutes} minutes before arrival. A ${taka(P.cancelFee)} fee is due.`);
        }
        return present(await load(q, userId, id));
      });
    },

    // Admin: all bookings, newest first.
    async adminList({ status, limit = 100 } = {}) {
      const params = [Math.min(Number(limit) || 100, 500)];
      let where = '';
      if (status) { params.push(status); where = 'WHERE b.status = $2'; }
      const { rows } = await db.query(
        `SELECT b.id, b.type, b.status, b.created_at, b.checked_in_at, b.checked_out_at, b.amount_due, b.paid_at,
                l.name AS lot_name, s.label AS slot, u.full_name, u.phone, u.plate_number
           FROM bookings b JOIN parking_lots l ON l.id=b.lot_id JOIN slots s ON s.id=b.slot_id JOIN users u ON u.id=b.user_id
           ${where} ORDER BY b.created_at DESC LIMIT $1`, params);
      return rows;
    },
  };
}
