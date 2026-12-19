import { AppError } from '../errors.js';
import { haversineM, requireNumber, requireText } from '../util.js';
import { expireDue } from './bookings.js';

// A slot is taken when its booking is active, or held and the hold has not expired yet.
// Expiry is evaluated against the clock inside the query, so a sleeping server never shows stale slots.
export const SLOT_TAKEN = `EXISTS (SELECT 1 FROM bookings b WHERE b.slot_id = s.id
    AND (b.status = 'active' OR (b.status = 'held' AND b.hold_expires_at > now())))`;

export function createLots({ db, config }) {
  const P = config.parking;

  async function addSlots(q, lotId, fromSeq, toSeq) {
    for (let seq = fromSeq; seq <= toSeq; seq++) {
      await q.query(`INSERT INTO slots (lot_id, seq, label) VALUES ($1,$2,$3)`,
        [lotId, seq, 'S-' + String(seq).padStart(2, '0')]);
    }
  }

  function lotInput(body, partial = false) {
    const out = {};
    if (!partial || body.name !== undefined) out.name = requireText(body.name, 'name', { min: 2, max: 100 });
    if (!partial || body.address !== undefined) out.address = requireText(body.address ?? '', 'address', { min: 0, max: 250 });
    if (!partial || body.lat !== undefined) out.lat = requireNumber(body.lat, 'lat', { min: -90, max: 90 });
    if (!partial || body.lng !== undefined) out.lng = requireNumber(body.lng, 'lng', { min: -180, max: 180 });
    if (body.rate_per_block !== undefined) out.rate_per_block = requireNumber(body.rate_per_block, 'rate_per_block', { min: 1, max: 10000, int: true });
    if (body.block_minutes !== undefined) out.block_minutes = requireNumber(body.block_minutes, 'block_minutes', { min: 1, max: 1440, int: true });
    return out;
  }

  const LOT_SELECT = `
    SELECT l.*,
      (SELECT count(*)::int FROM slots s WHERE s.lot_id = l.id AND s.is_active) AS total_slots,
      (SELECT count(*)::int FROM slots s WHERE s.lot_id = l.id AND s.is_active AND NOT ${SLOT_TAKEN}) AS available_slots,
      (SELECT count(*)::int FROM slots s WHERE s.lot_id = l.id AND s.is_active AND ${SLOT_TAKEN}) AS occupied_slots
    FROM parking_lots l`;

  return {
    // Driver app: active lots with live availability, nearest first.
    async nearby({ lat, lng, radius_km = 10, limit = 50 }) {
      await expireDue(db, config); // keeps notifications timely; availability is correct even without it
      const { rows } = await db.query(`${LOT_SELECT} WHERE l.is_active`);
      const hasPos = Number.isFinite(lat) && Number.isFinite(lng);
      return rows
        .map((l) => ({
          id: l.id, name: l.name, address: l.address, lat: l.lat, lng: l.lng,
          total_slots: l.total_slots, available_slots: l.available_slots,
          rate_per_block: l.rate_per_block, block_minutes: l.block_minutes,
          distance_m: hasPos ? Math.round(haversineM(lat, lng, l.lat, l.lng)) : null,
        }))
        .filter((l) => l.distance_m === null || l.distance_m <= radius_km * 1000)
        .sort((a, b) => (a.distance_m ?? 0) - (b.distance_m ?? 0) || a.name.localeCompare(b.name))
        .slice(0, limit);
    },

    async adminList() {
      const { rows } = await db.query(`${LOT_SELECT} ORDER BY l.created_at DESC`);
      return rows;
    },

    async create(body) {
      const lot = lotInput(body);
      const total = requireNumber(body.total_slots, 'total_slots', { min: 1, max: 1000, int: true });
      return db.tx(async (q) => {
        const { rows: [row] } = await q.query(
          `INSERT INTO parking_lots (name, address, lat, lng, rate_per_block, block_minutes)
           VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
          [lot.name, lot.address, lot.lat, lot.lng, lot.rate_per_block ?? P.ratePerBlock, lot.block_minutes ?? P.blockMinutes]);
        await addSlots(q, row.id, 1, total);
        return row;
      });
    },

    // Edit details, price, active flag and total slot count. Shrinking only removes free slots.
    async update(id, body) {
      const f = lotInput(body, true);
      return db.tx(async (q) => {
        const { rows: [lot] } = await q.query(`SELECT * FROM parking_lots WHERE id=$1 FOR UPDATE`, [id]);
        if (!lot) throw new AppError(404, 'not_found', 'Parking lot not found.');
        if (body.is_active !== undefined) f.is_active = Boolean(body.is_active);
        const keys = Object.keys(f);
        if (keys.length) {
          await q.query(`UPDATE parking_lots SET ${keys.map((k, i) => `${k}=$${i + 2}`).join(', ')} WHERE id=$1`,
            [id, ...keys.map((k) => f[k])]);
        }
        if (body.total_slots !== undefined) {
          const want = requireNumber(body.total_slots, 'total_slots', { min: 1, max: 1000, int: true });
          const { rows: [cur] } = await q.query(
            `SELECT count(*)::int AS n, coalesce(max(seq),0)::int AS max_seq FROM slots WHERE lot_id=$1 AND is_active`, [id]);
          if (want > cur.n) {
            // Re-activate previously removed slots first, then create new ones.
            const { rows: back } = await q.query(
              `UPDATE slots SET is_active=true WHERE id IN (
                 SELECT id FROM slots WHERE lot_id=$1 AND NOT is_active ORDER BY seq LIMIT $2) RETURNING id`, [id, want - cur.n]);
            const { rows: [m] } = await q.query(`SELECT coalesce(max(seq),0)::int AS max_seq FROM slots WHERE lot_id=$1`, [id]);
            const still = want - cur.n - back.length;
            if (still > 0) await addSlots(q, id, m.max_seq + 1, m.max_seq + still);
          } else if (want < cur.n) {
            const { rows: freed } = await q.query(
              `UPDATE slots SET is_active=false WHERE id IN (
                 SELECT s.id FROM slots s WHERE s.lot_id=$1 AND s.is_active AND NOT ${SLOT_TAKEN}
                 ORDER BY s.seq DESC LIMIT $2) RETURNING id`, [id, cur.n - want]);
            if (freed.length < cur.n - want) {
              throw new AppError(409, 'slots_in_use', 'Cannot remove that many slots: some are occupied or held right now.');
            }
          }
        }
        const { rows: [out] } = await q.query(`${LOT_SELECT} WHERE l.id=$1`, [id]);
        return out;
      });
    },

    // Admin: every slot with its current state and who holds it.
    async occupancy(lotId) {
      const { rows: [lot] } = await db.query(`SELECT id, name FROM parking_lots WHERE id=$1`, [lotId]);
      if (!lot) throw new AppError(404, 'not_found', 'Parking lot not found.');
      const { rows } = await db.query(
        `SELECT s.id, s.label, s.seq, s.is_active,
                b.id AS booking_id, b.status AS booking_status, b.type, b.hold_expires_at, b.checked_in_at,
                u.full_name, u.phone, u.plate_number
           FROM slots s
           LEFT JOIN LATERAL (
             SELECT * FROM bookings b WHERE b.slot_id = s.id
               AND (b.status='active' OR (b.status='held' AND b.hold_expires_at > now()))
             LIMIT 1) b ON true
           LEFT JOIN users u ON u.id = b.user_id
          WHERE s.lot_id=$1 ORDER BY s.seq`, [lotId]);
      return { lot, slots: rows.map((r) => ({ ...r, state: !r.is_active ? 'removed' : r.booking_status === 'active' ? 'occupied' : r.booking_status === 'held' ? 'held' : 'free' })) };
    },
  };
}
