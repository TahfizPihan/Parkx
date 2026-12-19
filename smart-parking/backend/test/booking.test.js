import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import { makeCtx } from './helpers.js';

let ctx, admin;
before(async () => { ctx = await makeCtx(); admin = await ctx.makeAdmin(); });
after(async () => { await ctx.close(); });

const LAT = 23.78, LNG = 90.41;
const book = (token, lot, extra = {}) => ctx.call('POST', '/bookings', { token, body: { lot_id: lot.id, type: 'instant', ...extra } });
const minutesFromNow = (m) => new Date(Date.now() + m * 60000).toISOString();
const shiftCheckin = (id, minutes) => ctx.db.query(`UPDATE bookings SET checked_in_at = now() - make_interval(secs => $2) WHERE id=$1`, [id, minutes * 60]);

test('lot list shows name, distance, total, available and price, nearest first', async () => {
  const far = await ctx.makeLot(admin.token, { name: 'Far Lot', lat: 23.80, lng: 90.43, total_slots: 5 });
  const near = await ctx.makeLot(admin.token, { name: 'Near Lot', lat: 23.7801, lng: 90.4101, total_slots: 4 });
  const u = await ctx.signup();
  const r = await ctx.call('GET', '/lots', { token: u.token, query: { lat: LAT, lng: LNG } });
  assert.equal(r.status, 200);
  const names = r.body.lots.map((l) => l.name);
  assert.ok(names.indexOf('Near Lot') < names.indexOf('Far Lot'));
  const n = r.body.lots.find((l) => l.name === 'Near Lot');
  assert.deepEqual(
    { total: n.total_slots, avail: n.available_slots, rate: n.rate_per_block, block: n.block_minutes },
    { total: 4, avail: 4, rate: 20, block: 30 });
  assert.ok(n.distance_m >= 0 && n.distance_m < 50, 'distance ' + n.distance_m);
  assert.equal(far.id !== near.id, true);
});

test('selecting a lot allocates and locks one slot; availability drops by one', async () => {
  const lot = await ctx.makeLot(admin.token, { total_slots: 3 });
  const u = await ctx.signup();
  const r = await book(u.token, lot);
  assert.equal(r.status, 201);
  assert.equal(r.body.status, 'held');
  assert.equal(r.body.slot, 'S-01');
  assert.ok(r.body.hold_seconds_left > 14 * 60 && r.body.hold_seconds_left <= 15 * 60);
  const lots = await ctx.call('GET', '/lots', { token: u.token });
  assert.equal(lots.body.lots.find((l) => l.id === lot.id).available_slots, 2);
});

test('CONCURRENCY: 12 drivers race for 3 slots -> exactly 3 win, each with a different slot', async () => {
  const lot = await ctx.makeLot(admin.token, { name: 'Race Lot', total_slots: 3 });
  const users = [];
  for (let i = 0; i < 12; i++) users.push(await ctx.signup());
  const results = await Promise.all(users.map((u) => book(u.token, lot)));
  const won = results.filter((r) => r.status === 201);
  const lost = results.filter((r) => r.status === 409);
  assert.equal(won.length, 3);
  assert.equal(lost.length, 9);
  assert.ok(lost.every((r) => r.body.error.code === 'lot_full'));
  assert.equal(new Set(won.map((r) => r.body.slot)).size, 3, 'two drivers got the same slot');
  const { rows } = await ctx.db.query(`SELECT count(*)::int AS n FROM bookings WHERE lot_id=$1 AND status='held'`, [lot.id]);
  assert.equal(rows[0].n, 3);
});

test('CONCURRENCY: one driver cannot hold two bookings even with simultaneous requests at two lots', async () => {
  const a = await ctx.makeLot(admin.token, { name: 'Dual A' });
  const b = await ctx.makeLot(admin.token, { name: 'Dual B' });
  const u = await ctx.signup();
  const rs = await Promise.all([book(u.token, a), book(u.token, b), book(u.token, a), book(u.token, b)]);
  assert.equal(rs.filter((r) => r.status === 201).length, 1);
  assert.ok(rs.filter((r) => r.status !== 201).every((r) => r.status === 409 && r.body.error.code === 'already_booked'));
});

test('instant booking: slot is released after 15 minutes with no charge, even without the background job', async () => {
  const lot = await ctx.makeLot(admin.token, { total_slots: 1 });
  const u1 = await ctx.signup(), u2 = await ctx.signup();
  const b1 = (await book(u1.token, lot)).body;
  assert.equal((await book(u2.token, lot)).body.error.code, 'lot_full');

  // 15 minutes pass (we move the clock by editing the stored expiry; no job runs)
  await ctx.db.query(`UPDATE bookings SET hold_expires_at = now() - interval '1 second' WHERE id=$1`, [b1.id]);

  const lots = await ctx.call('GET', '/lots', { token: u2.token });
  assert.equal(lots.body.lots.find((l) => l.id === lot.id).available_slots, 1, 'slot should read as free');
  const b2 = await book(u2.token, lot);
  assert.equal(b2.status, 201, 'a new driver can take the slot');

  const old = await ctx.call('GET', `/bookings/${b1.id}`, { token: u1.token });
  assert.equal(old.body.status, 'expired');
  assert.equal(old.body.amount_due, 0);
  const notes = await ctx.call('GET', '/notifications', { token: u1.token });
  assert.ok(notes.body.notifications.some((n) => n.type === 'booking_expired'));
  assert.ok(notes.body.notifications.some((n) => n.type === 'booking_confirmed'));
});

test('late arrival after the window cannot check in', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u = await ctx.signup();
  const b = (await book(u.token, lot)).body;
  await ctx.db.query(`UPDATE bookings SET hold_expires_at = now() - interval '1 second' WHERE id=$1`, [b.id]);
  const r = await ctx.call('POST', `/bookings/${b.id}/check-in`, { token: u.token, body: { lat: lot.lat, lng: lot.lng } });
  assert.equal(r.status, 409);
  assert.equal(r.body.error.code, 'not_held');
});

test('check-in needs GPS within 150 m of the lot', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u = await ctx.signup();
  const b = (await book(u.token, lot)).body;
  const far = await ctx.call('POST', `/bookings/${b.id}/check-in`, { token: u.token, body: { lat: lot.lat + 0.01, lng: lot.lng } });
  assert.equal(far.status, 422);
  assert.equal(far.body.error.code, 'too_far');
  const none = await ctx.call('POST', `/bookings/${b.id}/check-in`, { token: u.token, body: {} });
  assert.equal(none.status, 400);
  const ok = await ctx.call('POST', `/bookings/${b.id}/check-in`, { token: u.token, body: { lat: lot.lat + 0.0005, lng: lot.lng } });
  assert.equal(ok.status, 200);
  assert.equal(ok.body.status, 'active');
  assert.equal(ok.body.bill.amount, 20);
});

test('live bill follows the 20 Taka / 30 minute rounding and checkout stops the meter', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u = await ctx.signup();
  const b = (await book(u.token, lot)).body;
  await ctx.call('POST', `/bookings/${b.id}/check-in`, { token: u.token, body: { lat: lot.lat, lng: lot.lng } });

  const cases = [[0.5, 20], [30, 20], [30.5, 40], [61, 60], [95, 80]];
  for (const [mins, taka] of cases) {
    await shiftCheckin(b.id, mins);
    const cur = await ctx.call('GET', '/bookings/current', { token: u.token });
    assert.equal(cur.body.booking.bill.amount, taka, `${mins} min`);
  }
  await shiftCheckin(b.id, 61);
  const out = await ctx.call('POST', `/bookings/${b.id}/checkout`, { token: u.token });
  assert.equal(out.status, 200);
  assert.equal(out.body.status, 'checked_out');
  assert.equal(out.body.amount_due, 60);
  // The slot is free again as soon as the driver checks out.
  const lots = await ctx.call('GET', '/lots', { token: u.token });
  assert.equal(lots.body.lots.find((l) => l.id === lot.id).available_slots, 3);
  assert.equal((await ctx.call('POST', `/bookings/${b.id}/checkout`, { token: u.token })).status, 409);
});

test('instant booking can be cancelled for free', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u = await ctx.signup();
  const b = (await book(u.token, lot)).body;
  const c = await ctx.call('POST', `/bookings/${b.id}/cancel`, { token: u.token });
  assert.equal(c.body.status, 'cancelled');
  assert.equal(c.body.amount_due, 0);
  assert.equal((await book(u.token, lot)).status, 201, 'can book again immediately');
});

test('pre-booking: time window is enforced', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u = await ctx.signup();
  const mk = (arrival_time) => book(u.token, lot, { type: 'prebook', arrival_time });
  assert.equal((await mk(minutesFromNow(1))).body.error.code, 'invalid_arrival_time');
  assert.equal((await mk(minutesFromNow(60 * 5))).body.error.code, 'invalid_arrival_time');
  assert.equal((await mk('not a date')).body.error.code, 'invalid_arrival_time');
  const ok = await mk(minutesFromNow(60));
  assert.equal(ok.status, 201);
  assert.equal(ok.body.type, 'prebook');
  // Slot is locked from the moment of booking, until 15 min after the chosen arrival time.
  const secs = ok.body.hold_seconds_left;
  assert.ok(secs > 74 * 60 && secs <= 75 * 60, 'hold seconds ' + secs);
  // Too early to check in an hour ahead.
  const early = await ctx.call('POST', `/bookings/${ok.body.id}/check-in`, { token: u.token, body: { lat: lot.lat, lng: lot.lng } });
  assert.equal(early.body.error.code, 'too_early');
});

test('pre-booking cancellation: free early, fee when late; fee must be paid before booking again', async () => {
  const lot = await ctx.makeLot(admin.token, { total_slots: 5 });

  // 1) Free: more than 30 minutes before arrival.
  const u1 = await ctx.signup();
  const p1 = (await book(u1.token, lot, { type: 'prebook', arrival_time: minutesFromNow(90) })).body;
  await ctx.db.query(`UPDATE bookings SET created_at = now() - interval '1 hour' WHERE id=$1`, [p1.id]); // past the 5-min grace
  const c1 = await ctx.call('POST', `/bookings/${p1.id}/cancel`, { token: u1.token });
  assert.equal(c1.body.status, 'cancelled');
  assert.equal(c1.body.amount_due, 0);

  // 2) Late: arrival is 10 minutes away and the grace period has passed.
  const u2 = await ctx.signup();
  const p2 = (await book(u2.token, lot, { type: 'prebook', arrival_time: minutesFromNow(10) })).body;
  await ctx.db.query(`UPDATE bookings SET created_at = now() - interval '1 hour' WHERE id=$1`, [p2.id]);
  const c2 = await ctx.call('POST', `/bookings/${p2.id}/cancel`, { token: u2.token });
  assert.equal(c2.body.status, 'cancelled_late');
  assert.equal(c2.body.amount_due, 20);
  const blocked = await book(u2.token, lot);
  assert.equal(blocked.status, 402);
  assert.equal(blocked.body.error.code, 'dues_outstanding');

  // Pay the fee, then booking works again.
  const pay = await ctx.call('POST', '/payments', { token: u2.token, body: { booking_id: p2.id, method: 'bkash' } });
  assert.equal(pay.body.status, 'succeeded');
  assert.equal(pay.body.receipt.data.kind, 'cancellation_fee');
  assert.equal((await book(u2.token, lot)).status, 201);

  // 3) Grace: cancelling within 5 minutes of booking is always free.
  const u3 = await ctx.signup();
  const p3 = (await book(u3.token, lot, { type: 'prebook', arrival_time: minutesFromNow(10) })).body;
  const c3 = await ctx.call('POST', `/bookings/${p3.id}/cancel`, { token: u3.token });
  assert.equal(c3.body.status, 'cancelled');
});

test('pre-booking no-show: fee is charged after the 15-minute window', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u = await ctx.signup();
  const p = (await book(u.token, lot, { type: 'prebook', arrival_time: minutesFromNow(30) })).body;
  await ctx.db.query(`UPDATE bookings SET hold_expires_at = now() - interval '1 second' WHERE id=$1`, [p.id]);
  const r = await ctx.call('GET', `/bookings/${p.id}`, { token: u.token });
  assert.equal(r.body.status, 'no_show');
  assert.equal(r.body.amount_due, 20);
  const dues = await ctx.call('GET', '/bookings/dues', { token: u.token });
  assert.equal(dues.body.bookings.length, 1);
});

test("a driver cannot see or change another driver's booking", async () => {
  const lot = await ctx.makeLot(admin.token);
  const a = await ctx.signup(), b = await ctx.signup();
  const bk = (await book(a.token, lot)).body;
  for (const [m, p] of [['GET', `/bookings/${bk.id}`], ['POST', `/bookings/${bk.id}/cancel`], ['POST', `/bookings/${bk.id}/checkout`]]) {
    assert.equal((await ctx.call(m, p, { token: b.token })).status, 404, `${m} ${p}`);
  }
  assert.equal((await ctx.call('GET', '/bookings/not-a-uuid', { token: a.token })).status, 404);
});

test('the background job releases expired holds and sends a one-time "expiring soon" reminder', async () => {
  const lot = await ctx.makeLot(admin.token);
  const u1 = await ctx.signup(), u2 = await ctx.signup();
  const soon = (await book(u1.token, lot)).body;
  const gone = (await book(u2.token, lot)).body;
  await ctx.db.query(`UPDATE bookings SET hold_expires_at = now() + interval '4 minutes' WHERE id=$1`, [soon.id]);
  await ctx.db.query(`UPDATE bookings SET hold_expires_at = now() - interval '1 second' WHERE id=$1`, [gone.id]);

  assert.equal((await ctx.call('POST', '/internal/tick')).status, 403);
  assert.equal((await ctx.call('POST', '/internal/tick', { })).status, 403);
  const tick = await ctx.app.inject({ method: 'POST', url: '/internal/tick', headers: { 'x-internal-secret': 's3cret' } });
  assert.equal(tick.statusCode, 200);
  assert.deepEqual(JSON.parse(tick.body), { expired: 1, warned: 1 });
  const again = await ctx.app.inject({ method: 'POST', url: '/internal/tick', headers: { 'x-internal-secret': 's3cret' } });
  assert.deepEqual(JSON.parse(again.body), { expired: 0, warned: 0 }); // idempotent

  const n = (await ctx.call('GET', '/notifications', { token: u1.token })).body.notifications;
  assert.equal(n.filter((x) => x.type === 'hold_expiring').length, 1);
});
