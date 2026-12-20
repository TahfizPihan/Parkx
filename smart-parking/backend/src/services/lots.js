import { AppError } from '../errors.js';
import { haversineM, requireNumber, requireText } from '../util.js';
import { colOf, rec, recs, docId, runTx } from '../store.js';
import { expireDue, isTaken } from './bookings.js';

// Data model: parking_lots/{id} (with total_slots kept up to date) and slots/{lotId_seq}.
// Slot taken-ness comes from slot_holds (see bookings.js).
export function createLots({ db, config }) {
  const P = config.parking;
  const col = colOf(db);
  const slotId = (lotId, seq) => `${lotId}_${seq}`;
  const slotLabel = (seq) => 'S-' + String(seq).padStart(2, '0');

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

  // Lot as the apps see it, with live counts. `holds` = this lot's slot_holds.
  function view(lot, holds, now = Date.now()) {
    const occupied = holds.filter((h) => isTaken(h, now)).length;
    return {
      id: lot.id, name: lot.name, address: lot.address, lat: lot.lat, lng: lot.lng,
      rate_per_block: lot.rate_per_block, block_minutes: lot.block_minutes, is_active: lot.is_active, created_at: lot.created_at,
      total_slots: lot.total_slots, available_slots: Math.max(0, lot.total_slots - occupied), occupied_slots: occupied,
    };
  }
  const holdsByLot = (holds) => {
    const m = new Map();
    for (const h of holds) m.set(h.lot_id, [...(m.get(h.lot_id) ?? []), h]);
    return m;
  };

  async function writeSlots(lotId, fromSeq, toSeq) {
    for (let a = fromSeq; a <= toSeq; a += 400) {
      const batch = db.batch();
      for (let seq = a; seq <= Math.min(toSeq, a + 399); seq++) {
        batch.set(col('slots').doc(slotId(lotId, seq)), { lot_id: lotId, seq, label: slotLabel(seq), is_active: true });
      }
      await batch.commit();
    }
  }

  const self = {
    // Driver app: active lots with live availability, nearest first.
    async nearby({ lat, lng, radius_km = 10, limit = 50 }) {
      await expireDue(db, config); // keeps notifications timely; availability is correct even without it
      const lots = recs(await col('parking_lots').where('is_active', '==', true).get());
      const by = holdsByLot(recs(await col('slot_holds').get()));
      const hasPos = Number.isFinite(lat) && Number.isFinite(lng);
      return lots
        .map((l) => ({
          ...view(l, by.get(l.id) ?? []),
          distance_m: hasPos ? Math.round(haversineM(lat, lng, l.lat, l.lng)) : null,
        }))
        .map(({ is_active, created_at, occupied_slots, ...l }) => l)
        .filter((l) => l.distance_m === null || l.distance_m <= radius_km * 1000)
        .sort((a, b) => (a.distance_m ?? 0) - (b.distance_m ?? 0) || a.name.localeCompare(b.name))
        .slice(0, limit);
    },

    async adminList() {
      const lots = recs(await col('parking_lots').get());
      const by = holdsByLot(recs(await col('slot_holds').get()));
      return lots.map((l) => view(l, by.get(l.id) ?? [])).sort((a, b) => b.created_at - a.created_at);
    },

    async create(body) {
      const lot = lotInput(body);
      const total = requireNumber(body.total_slots, 'total_slots', { min: 1, max: 1000, int: true });
      const ref = col('parking_lots').doc();
      await writeSlots(ref.id, 1, total); // slots first, so a lot is never visible without its slots
      const data = {
        name: lot.name, address: lot.address, lat: lot.lat, lng: lot.lng,
        rate_per_block: lot.rate_per_block ?? P.ratePerBlock, block_minutes: lot.block_minutes ?? P.blockMinutes,
        is_active: true, total_slots: total, booking_seq: 0, created_at: new Date(),
      };
      await ref.set(data);
      return view({ id: ref.id, ...data }, []);
    },

    // Edit details, price, active flag and total slot count. Shrinking only removes free slots.
    async update(id, body) {
      const f = lotInput(body, true);
      if (body.is_active !== undefined) f.is_active = Boolean(body.is_active);
      const want = body.total_slots === undefined ? null : requireNumber(body.total_slots, 'total_slots', { min: 1, max: 1000, int: true });
      const lotId = docId(id, 'not_found', 'Parking lot not found.');

      return runTx(db, async (tx) => {
        const lot = rec(await tx.get(col('parking_lots').doc(lotId)));
        const slots = recs(await tx.get(col('slots').where('lot_id', '==', lotId)));
        const holds = recs(await tx.get(col('slot_holds').where('lot_id', '==', lotId)));
        if (!lot) throw new AppError(404, 'not_found', 'Parking lot not found.');

        const patch = { ...f };
        const holdBySlot = new Map(holds.map((h) => [h.id, h]));
        const active = slots.filter((s) => s.is_active);
        if (want !== null && want !== active.length) {
          if (Math.abs(want - active.length) > 400) throw new AppError(400, 'invalid_total_slots', 'Change the slot count by at most 400 at a time.');
          if (want > active.length) {
            // Re-activate previously removed slots first, then create new ones.
            let need = want - active.length;
            for (const s of slots.filter((x) => !x.is_active).sort((a, b) => a.seq - b.seq)) {
              if (need <= 0) break;
              tx.update(col('slots').doc(s.id), { is_active: true });
              need--;
            }
            let seq = Math.max(0, ...slots.map((s) => s.seq));
            while (need-- > 0) {
              seq++;
              tx.set(col('slots').doc(slotId(lotId, seq)), { lot_id: lotId, seq, label: slotLabel(seq), is_active: true });
            }
          } else {
            const free = active.filter((s) => !holdBySlot.has(s.id) || !isTaken(holdBySlot.get(s.id))).sort((a, b) => b.seq - a.seq);
            if (free.length < active.length - want) {
              throw new AppError(409, 'slots_in_use', 'Cannot remove that many slots: some are occupied or held right now.');
            }
            for (const s of free.slice(0, active.length - want)) tx.update(col('slots').doc(s.id), { is_active: false });
          }
          patch.total_slots = want;
        }
        patch.booking_seq = (lot.booking_seq ?? 0) + 1; // serialises with simultaneous bookings at this lot
        tx.update(col('parking_lots').doc(lotId), patch);
        return view({ ...lot, ...patch }, holds);
      });
    },

    // Admin: every slot with its current state and who holds it.
    async occupancy(lotId) {
      const id = docId(lotId, 'not_found', 'Parking lot not found.');
      const lot = rec(await col('parking_lots').doc(id).get());
      if (!lot) throw new AppError(404, 'not_found', 'Parking lot not found.');
      const slots = recs(await col('slots').where('lot_id', '==', id).get()).sort((a, b) => a.seq - b.seq);
      const holds = recs(await col('slot_holds').where('lot_id', '==', id).get()).filter((h) => isTaken(h));
      const holdBySlot = new Map(holds.map((h) => [h.id, h]));
      const users = new Map();
      const ids = [...new Set(holds.map((h) => h.user_id))];
      if (ids.length) for (const s of await db.getAll(...ids.map((u) => col('users').doc(u)))) if (s.exists) users.set(s.id, rec(s));
      return {
        lot: { id: lot.id, name: lot.name },
        slots: slots.map((s) => {
          const h = holdBySlot.get(s.id);
          const u = h ? users.get(h.user_id) ?? {} : {};
          return {
            id: s.id, label: s.label, seq: s.seq, is_active: s.is_active,
            booking_id: h?.booking_id ?? null, booking_status: h?.status ?? null, type: h?.type ?? null,
            hold_expires_at: h?.hold_expires_at ?? null, checked_in_at: h?.checked_in_at ?? null,
            full_name: u.full_name ?? null, phone: u.phone ?? null, plate_number: u.plate_number ?? null,
            state: !s.is_active ? 'removed' : h?.status === 'active' ? 'occupied' : h?.status === 'held' ? 'held' : 'free',
          };
        }),
      };
    },
  };
  return self;
}
