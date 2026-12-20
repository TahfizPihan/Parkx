import { AppError } from './errors.js';

// Everything Smart Parking stores lives under ONE document, smartparking/v1, so it can share a Firebase
// project with other apps (for example ParkX) without touching their collections.
export function colOf(db) {
  const root = db.collection('smartparking').doc('v1');
  return (name) => root.collection(name);
}

export const toDate = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : v ?? null);

// A document snapshot -> plain object with its id and real Date objects.
export function rec(snap) {
  if (!snap || !snap.exists) return null;
  const out = { id: snap.id };
  for (const [k, v] of Object.entries(snap.data())) out[k] = v && typeof v.toDate === 'function' ? v.toDate() : v;
  return out;
}
export const recs = (qs) => qs.docs.map(rec);

// Firestore ids may not contain '/' and similar; anything odd from a client is simply "not found".
export function docId(id, code = 'not_found', message = 'Not found.') {
  if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,100}$/.test(id)) throw new AppError(404, code, message);
  return id;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const isContention = (e) => e && (e.code === 10 || e.code === 'ABORTED' || /ABORTED|contention/i.test(String(e.message)));

// Firestore transactions are retried by the SDK a few times when another request touches the same
// documents. Under a burst (12 drivers on one lot) a few can still give up, so we retry with a short random pause.
export async function runTx(db, fn, tries = 12) {
  for (let i = 0; ; i++) {
    try {
      return await db.runTransaction(fn, { maxAttempts: 5 });
    } catch (e) {
      if (!isContention(e) || i >= tries - 1) throw e;
      await sleep(15 + Math.random() * 40 * (i + 1));
    }
  }
}

// Bangladesh has no daylight saving: Dhaka = UTC+6.
export const dhakaDay = (d = new Date()) => new Date(d.getTime() + 6 * 3600e3).toISOString().slice(0, 10).replace(/-/g, '');

// Deletes documents in groups (Firestore allows 500 writes per batch).
export async function deleteAll(db, snaps) {
  for (let i = 0; i < snaps.length; i += 400) {
    const batch = db.batch();
    for (const s of snaps.slice(i, i + 400)) batch.delete(s.ref);
    await batch.commit();
  }
}

// Reads a document or query through `r`, which is either the database itself or a transaction.
// (A transaction reads with tx.get(x); the database reads with x.get().)
export const readVia = (r, x) => (typeof r.runTransaction === 'function' ? x.get() : r.get(x));
