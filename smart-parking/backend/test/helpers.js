import crypto from 'node:crypto';
import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { colOf, recs, rec } from '../src/store.js';
import { FakeFirestore } from './fakeFirestore.js';
import { Firestore } from '@google-cloud/firestore';
import { createPaymentProvider } from '../src/providers/payments.js';
import { buildApp } from '../src/app.js';

// By default tests run on the in-memory stand-in (test/fakeFirestore.js). With FIRESTORE_EMULATOR_HOST set
// they run against the real Firestore emulator instead (npm run test:emulator), one project id per context.
const useEmulator = !!process.env.FIRESTORE_EMULATOR_HOST;

export async function makeCtx(env = {}) {
  const projectId = 'demo-sp-' + crypto.randomBytes(4).toString('hex');
  const config = loadConfig({ NODE_ENV: 'test', FIREBASE_PROJECT_ID: projectId, AUTH_CACHE_SEC: '0', OTP_COOLDOWN_SEC: '0', INTERNAL_SECRET: 's3cret', ...env });
  const db = useEmulator ? await createDb(config) : new FakeFirestore();
  const col = colOf(db);

  const sent = [];
  const sms = { name: 'test', async send(to, message) { sent.push({ to, message }); } };
  const app = await buildApp({ db, config, sms, provider: createPaymentProvider(config) });
  await app.ready();

  const call = async (method, path, { token, body, query } = {}) => {
    const res = await app.inject({ method, url: path, payload: body, query, headers: token ? { authorization: 'Bearer ' + token } : {} });
    return { status: res.statusCode, body: res.body ? JSON.parse(res.body) : null };
  };
  const codeFor = (phone) => {
    const m = [...sent].reverse().find((s) => s.to === phone);
    return m?.message.match(/code: (\d{6})/)?.[1];
  };

  // Unique per context: 017 + 2 random digits + 6-digit counter (valid BD mobile format, never repeats).
  let n = 0;
  const prefix = String(crypto.randomInt(10, 100));
  const nextPhone = () => '017' + prefix + String(++n).padStart(6, '0');

  async function signup(phone = nextPhone(), extra = {}) {
    const profile = { full_name: 'Test Driver', plate_number: 'DHAKA METRO GA 11-1234', driving_license: 'DL1234567', ...extra };
    const r1 = await call('POST', '/auth/request-otp', { body: { phone, ...profile } });
    if (r1.status !== 200) throw new Error('request-otp failed: ' + JSON.stringify(r1.body));
    const full = '+88' + phone;
    const r2 = await call('POST', '/auth/verify-otp', { body: { phone, code: codeFor(full) } });
    if (r2.status !== 200) throw new Error('verify-otp failed: ' + JSON.stringify(r2.body));
    return { token: r2.body.token, user: r2.body.user, phone };
  }

  async function makeAdmin() {
    const a = await signup();
    await col('users').doc(a.user.id).update({ role: 'admin' });
    return a;
  }

  async function makeLot(adminToken, over = {}) {
    const r = await call('POST', '/admin/lots', { token: adminToken, body: { name: 'Test Lot', address: 'Dhaka', lat: 23.78, lng: 90.41, total_slots: 3, ...over } });
    if (r.status !== 201) throw new Error('lot failed: ' + JSON.stringify(r.body));
    return r.body;
  }

  async function close() {
    await app.close();
    await db.terminate();
  }

  // Test-only helpers that reach into the data the way the old SQL UPDATE/SELECTs did.
  const data = {
    col,
    // Change fields on a booking and keep its slot_hold copy of hold_expires_at / checked_in_at in step.
    async patchBooking(id, patch) {
      const bref = col('bookings').doc(id);
      const b = rec(await bref.get());
      await bref.update(patch);
      const holdPatch = {};
      for (const k of ['hold_expires_at', 'checked_in_at']) if (k in patch) holdPatch[k] = patch[k];
      if (Object.keys(holdPatch).length && b.slot_id) {
        const href = col('slot_holds').doc(b.slot_id);
        if ((await href.get()).exists) await href.update(holdPatch);
      }
    },
    async otpsFor(phone) { return recs(await col('otp_codes').where('phone', '==', phone).get()); },
    async expireOtps(phone) { for (const o of await this.otpsFor(phone)) await col('otp_codes').doc(o.id).update({ expires_at: new Date(Date.now() - 1000) }); },
    async paymentsFor(bookingId) { return recs(await col('payments').where('booking_id', '==', bookingId).get()).sort((a, b) => a.created_at - b.created_at); },
    async receiptsFor(bookingId) { return recs(await col('receipts').where('booking_id', '==', bookingId).get()); },
    async slotsFor(lotId) { return recs(await col('slots').where('lot_id', '==', lotId).get()); },
    async heldFor(lotId) { return recs(await col('bookings').where('lot_id', '==', lotId).where('status', '==', 'held').get()); },
  };

  return { app, db, data, config, call, sent, codeFor, signup, makeAdmin, makeLot, close };
}
