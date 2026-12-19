import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import { makeCtx } from './helpers.js';

let ctx;
before(async () => { ctx = await makeCtx(); });
after(async () => { await ctx.close(); });

test('new user signs up with 4 fields + OTP, then logs in with phone + OTP only', async () => {
  const phone = '01712000001';
  const r1 = await ctx.call('POST', '/auth/request-otp', { body: { phone, full_name: 'Rahim Uddin', plate_number: 'dhaka metro ha 12-3456', driving_license: 'dl-998877' } });
  assert.equal(r1.status, 200);
  assert.equal(r1.body.is_new_user, true);
  const v = await ctx.call('POST', '/auth/verify-otp', { body: { phone, code: ctx.codeFor('+8801712000001') } });
  assert.equal(v.status, 200);
  assert.equal(v.body.user.phone, '+8801712000001');
  assert.equal(v.body.user.plate_number, 'DHAKA METRO HA 12-3456'); // upper-cased
  assert.ok(v.body.token.length > 30);

  const me = await ctx.call('GET', '/me', { token: v.body.token });
  assert.equal(me.body.full_name, 'Rahim Uddin');

  // Second login: only the phone is needed.
  const r2 = await ctx.call('POST', '/auth/request-otp', { body: { phone } });
  assert.equal(r2.status, 200);
  assert.equal(r2.body.is_new_user, false);
  const v2 = await ctx.call('POST', '/auth/verify-otp', { body: { phone, code: ctx.codeFor('+8801712000001') } });
  assert.equal(v2.status, 200);
  assert.equal(v2.body.user.id, v.body.user.id);
});

test('new phone without sign-up details is rejected', async () => {
  const r = await ctx.call('POST', '/auth/request-otp', { body: { phone: '01712000002' } });
  assert.equal(r.status, 400);
  assert.equal(r.body.error.code, 'signup_required');
  // Partial details are rejected field by field.
  const partial = await ctx.call('POST', '/auth/request-otp', { body: { phone: '01712000002', full_name: 'Only Name' } });
  assert.equal(partial.body.error.code, 'invalid_plate_number');
});

test('the OTP is never stored in plain text', async () => {
  await ctx.signup('01712000003');
  const { rows } = await ctx.db.query(`SELECT code_hash FROM otp_codes WHERE phone='+8801712000003'`);
  const code = ctx.codeFor('+8801712000003');
  assert.ok(rows.length >= 1);
  assert.ok(!rows[0].code_hash.includes(code));
  assert.equal(rows[0].code_hash.length, 64);
});

test('wrong code is rejected, attempts are counted, and 5 wrong tries lock the code', async () => {
  const phone = '01712000004';
  await ctx.call('POST', '/auth/request-otp', { body: { phone, full_name: 'A B', plate_number: 'DHAKA 1234', driving_license: 'DL12345' } });
  const real = ctx.codeFor('+8801712000004');
  const wrong = real === '000000' ? '111111' : '000000';
  for (let i = 1; i <= 5; i++) {
    const r = await ctx.call('POST', '/auth/verify-otp', { body: { phone, code: wrong } });
    assert.equal(r.status, 400);
    assert.equal(r.body.error.code, 'wrong_code');
    assert.equal(r.body.error.attempts_left, 5 - i);
  }
  const locked = await ctx.call('POST', '/auth/verify-otp', { body: { phone, code: real } });
  assert.equal(locked.status, 429); // even the right code no longer works
  assert.equal(locked.body.error.code, 'otp_locked');
});

test('a code works once only (no replay)', async () => {
  const phone = '01712000005';
  await ctx.signup(phone);
  const again = await ctx.call('POST', '/auth/verify-otp', { body: { phone, code: ctx.codeFor('+8801712000005') } });
  assert.equal(again.status, 400);
  assert.equal(again.body.error.code, 'otp_expired');
});

test('an expired code is rejected', async () => {
  const phone = '01712000006';
  await ctx.call('POST', '/auth/request-otp', { body: { phone, full_name: 'A B', plate_number: 'DHAKA 1234', driving_license: 'DL12345' } });
  await ctx.db.query(`UPDATE otp_codes SET expires_at = now() - interval '1 second' WHERE phone='+8801712000006'`);
  const r = await ctx.call('POST', '/auth/verify-otp', { body: { phone, code: ctx.codeFor('+8801712000006') } });
  assert.equal(r.body.error.code, 'otp_expired');
});

test('OTP requests are rate limited: cooldown and per-hour cap', async () => {
  const strict = await makeCtx({ OTP_COOLDOWN_SEC: '60' });
  try {
    const body = { phone: '01712000007', full_name: 'A B', plate_number: 'DHAKA 1234', driving_license: 'DL12345' };
    assert.equal((await strict.call('POST', '/auth/request-otp', { body })).status, 200);
    const second = await strict.call('POST', '/auth/request-otp', { body });
    assert.equal(second.status, 429);
    assert.equal(second.body.error.code, 'otp_cooldown');
  } finally { await strict.close(); }

  const phone = '01712000008';
  const body = { phone, full_name: 'A B', plate_number: 'DHAKA 1234', driving_license: 'DL12345' };
  for (let i = 0; i < 5; i++) assert.equal((await ctx.call('POST', '/auth/request-otp', { body })).status, 200);
  const sixth = await ctx.call('POST', '/auth/request-otp', { body });
  assert.equal(sixth.status, 429);
  assert.equal(sixth.body.error.code, 'otp_limit');
});

test('API needs a valid token; logout ends the session', async () => {
  assert.equal((await ctx.call('GET', '/me')).status, 401);
  assert.equal((await ctx.call('GET', '/me', { token: 'nope' })).status, 401);
  const u = await ctx.signup('01712000009');
  assert.equal((await ctx.call('GET', '/me', { token: u.token })).status, 200);
  await ctx.call('POST', '/auth/logout', { token: u.token });
  assert.equal((await ctx.call('GET', '/me', { token: u.token })).status, 401);
});

test('drivers cannot use admin endpoints', async () => {
  const u = await ctx.signup('01712000010');
  assert.equal((await ctx.call('GET', '/admin/lots', { token: u.token })).status, 403);
  assert.equal((await ctx.call('POST', '/admin/lots', { token: u.token, body: { name: 'x' } })).status, 403);
});

test('dev OTP code is only echoed by the console SMS provider, never in production', async () => {
  const r = await ctx.call('POST', '/auth/request-otp', { body: { phone: '01712000011', full_name: 'A B', plate_number: 'DHAKA 1234', driving_license: 'DL12345' } });
  assert.equal(r.body.dev_code, undefined); // the test provider is not "console"
});
