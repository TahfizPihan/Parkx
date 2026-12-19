import crypto from 'node:crypto';
import pg from 'pg';
import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { migrate } from '../src/migrate.js';
import { createPaymentProvider } from '../src/providers/payments.js';
import { buildApp } from '../src/app.js';

// Tests need a real PostgreSQL. Point TEST_PG_ADMIN_URL at one (default: local port 54329).
const ADMIN_URL = process.env.TEST_PG_ADMIN_URL || 'postgres://postgres@127.0.0.1:54329/postgres';

export async function makeCtx(env = {}) {
  const dbName = 'sp_test_' + crypto.randomBytes(4).toString('hex');
  const admin = new pg.Client({ connectionString: ADMIN_URL });
  await admin.connect();
  await admin.query(`CREATE DATABASE ${dbName}`);
  await admin.end();

  const url = ADMIN_URL.replace(/\/[^/]*$/, '/' + dbName);
  const config = loadConfig({ NODE_ENV: 'test', DATABASE_URL: url, OTP_COOLDOWN_SEC: '0', INTERNAL_SECRET: 's3cret', ...env });
  const db = createDb(url, { max: 20 });
  await migrate(db);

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
    await db.query(`UPDATE users SET role='admin' WHERE id=$1`, [a.user.id]);
    return a;
  }

  async function makeLot(adminToken, over = {}) {
    const r = await call('POST', '/admin/lots', { token: adminToken, body: { name: 'Test Lot', address: 'Dhaka', lat: 23.78, lng: 90.41, total_slots: 3, ...over } });
    if (r.status !== 201) throw new Error('lot failed: ' + JSON.stringify(r.body));
    return r.body;
  }

  async function close() {
    await app.close();
    await db.close();
    const a = new pg.Client({ connectionString: ADMIN_URL });
    await a.connect();
    await a.query(`DROP DATABASE IF EXISTS ${dbName} WITH (FORCE)`);
    await a.end();
  }

  return { app, db, config, call, sent, codeFor, signup, makeAdmin, makeLot, close };
}
