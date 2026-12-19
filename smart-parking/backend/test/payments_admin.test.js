import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import { makeCtx } from './helpers.js';

let ctx, admin, lot;
before(async () => { ctx = await makeCtx(); admin = await ctx.makeAdmin(); lot = await ctx.makeLot(admin.token, { name: 'Pay Lot', total_slots: 6 }); });
after(async () => { await ctx.close(); });

// Book, arrive, park for `mins`, check out. Returns the checked-out booking.
async function parked(mins, userOverride) {
  const u = userOverride ?? (await ctx.signup());
  const b = (await ctx.call('POST', '/bookings', { token: u.token, body: { lot_id: lot.id, type: 'instant' } })).body;
  await ctx.call('POST', `/bookings/${b.id}/check-in`, { token: u.token, body: { lat: lot.lat, lng: lot.lng } });
  await ctx.db.query(`UPDATE bookings SET checked_in_at = now() - make_interval(secs => $2) WHERE id=$1`, [b.id, mins * 60]);
  const out = (await ctx.call('POST', `/bookings/${b.id}/checkout`, { token: u.token })).body;
  return { u, b: out };
}

for (const [method, label] of [['bkash', 'bKash'], ['nagad', 'Nagad'], ['card', 'Card']]) {
  test(`pay with ${label}: booking completes and a receipt is issued`, async () => {
    const { u, b } = await parked(45);
    assert.equal(b.amount_due, 40);
    const r = await ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method } });
    assert.equal(r.status, 200);
    assert.equal(r.body.status, 'succeeded');
    const rc = r.body.receipt;
    assert.match(rc.receipt_no, /^SP-\d{8}-\d{6}$/);
    assert.equal(rc.data.amount, 40);
    assert.equal(rc.data.method, method);
    assert.equal(rc.data.method_label, label);
    assert.equal(rc.data.lot, 'Pay Lot');
    assert.equal(rc.data.parked_minutes, 45);
    assert.equal(rc.data.kind, 'parking');
    assert.equal(rc.data.currency, 'BDT');
    const done = await ctx.call('GET', `/bookings/${b.id}`, { token: u.token });
    assert.equal(done.body.status, 'completed');
    assert.equal(done.body.paid, true);
    const again = await ctx.call('GET', `/bookings/${b.id}/receipt`, { token: u.token });
    assert.equal(again.body.receipt_no, rc.receipt_no);
  });
}

test('a failed payment leaves the bill unpaid and can be retried; no receipt yet', async () => {
  const { u, b } = await parked(10);
  const bad = await ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method: 'card', simulate: 'fail' } });
  assert.equal(bad.status, 402);
  assert.equal(bad.body.error.code, 'payment_failed');
  assert.equal((await ctx.call('GET', `/bookings/${b.id}/receipt`, { token: u.token })).status, 404);
  assert.equal((await ctx.call('GET', `/bookings/${b.id}`, { token: u.token })).body.status, 'checked_out');
  const ok = await ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method: 'card' } });
  assert.equal(ok.body.status, 'succeeded');
  const { rows } = await ctx.db.query(`SELECT status FROM payments WHERE booking_id=$1 ORDER BY created_at`, [b.id]);
  assert.deepEqual(rows.map((r) => r.status), ['failed', 'succeeded']);
});

test('paying twice (even simultaneously) charges once and issues one receipt', async () => {
  const { u, b } = await parked(10);
  const rs = await Promise.all([1, 2, 3, 4].map(() => ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method: 'bkash' } })));
  assert.equal(rs.filter((r) => r.status === 200).length, 1);
  assert.ok(rs.filter((r) => r.status !== 200).every((r) => r.status === 409));
  const { rows: pay } = await ctx.db.query(`SELECT count(*)::int AS n FROM payments WHERE booking_id=$1 AND status='succeeded'`, [b.id]);
  const { rows: rec } = await ctx.db.query(`SELECT count(*)::int AS n FROM receipts WHERE booking_id=$1`, [b.id]);
  assert.equal(pay[0].n, 1);
  assert.equal(rec[0].n, 1);
});

test('cannot pay for a booking that is not finished, or someone else\'s, or with an unknown method', async () => {
  const u = await ctx.signup();
  const b = (await ctx.call('POST', '/bookings', { token: u.token, body: { lot_id: lot.id, type: 'instant' } })).body;
  const early = await ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method: 'bkash' } });
  assert.equal(early.body.error.code, 'nothing_due');
  const other = await ctx.signup();
  assert.equal((await ctx.call('POST', '/payments', { token: other.token, body: { booking_id: b.id, method: 'bkash' } })).status, 404);
  assert.equal((await ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method: 'cash' } })).body.error.code, 'invalid_method');
});

test('checkout leaves dues that block a new booking until paid', async () => {
  const { u, b } = await parked(5);
  const blocked = await ctx.call('POST', '/bookings', { token: u.token, body: { lot_id: lot.id, type: 'instant' } });
  assert.equal(blocked.status, 402);
  await ctx.call('POST', '/payments', { token: u.token, body: { booking_id: b.id, method: 'nagad' } });
  assert.equal((await ctx.call('POST', '/bookings', { token: u.token, body: { lot_id: lot.id, type: 'instant' } })).status, 201);
});

// ── admin ──
test('admin can add a lot, edit it, and change the total slot count', async () => {
  const l = await ctx.makeLot(admin.token, { name: 'Admin Lot', total_slots: 4, rate_per_block: 30 });
  assert.equal(l.rate_per_block, 30);
  const edit = await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { name: 'Renamed', total_slots: 6 } });
  assert.equal(edit.body.name, 'Renamed');
  assert.equal(edit.body.total_slots, 6);
  const shrink = await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { total_slots: 2 } });
  assert.equal(shrink.body.total_slots, 2);
  const grow = await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { total_slots: 3 } });
  assert.equal(grow.body.total_slots, 3);
  const { rows } = await ctx.db.query(`SELECT count(*)::int AS n FROM slots WHERE lot_id=$1`, [l.id]);
  assert.equal(rows[0].n, 6, 'removed slots are re-used, not duplicated');
  assert.equal((await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { lat: 999 } })).status, 400);
  assert.equal((await ctx.call('POST', '/admin/lots', { token: admin.token, body: { name: 'x', lat: 1, lng: 1, total_slots: 0 } })).status, 400);
});

test('admin cannot shrink a lot below the number of occupied slots; new price does not change a running booking', async () => {
  const l = await ctx.makeLot(admin.token, { name: 'Busy Lot', total_slots: 2 });
  const u1 = await ctx.signup(), u2 = await ctx.signup();
  const b1 = (await ctx.call('POST', '/bookings', { token: u1.token, body: { lot_id: l.id, type: 'instant' } })).body;
  await ctx.call('POST', '/bookings', { token: u2.token, body: { lot_id: l.id, type: 'instant' } });
  const r = await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { total_slots: 1 } });
  assert.equal(r.status, 409);
  assert.equal(r.body.error.code, 'slots_in_use');
  await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { rate_per_block: 99 } });
  const again = await ctx.call('GET', `/bookings/${b1.id}`, { token: u1.token });
  assert.equal(again.body.rate_per_block, 20);
  // A deactivated lot disappears from the driver list.
  await ctx.call('PATCH', `/admin/lots/${l.id}`, { token: admin.token, body: { is_active: false } });
  const u3 = await ctx.signup();
  const list = await ctx.call('GET', '/lots', { token: u3.token });
  assert.ok(!list.body.lots.some((x) => x.id === l.id));
});

test('admin sees occupied slots, bookings and payment history', async () => {
  const l = await ctx.makeLot(admin.token, { name: 'Monitor Lot', total_slots: 3 });
  const u1 = await ctx.signup(), u2 = await ctx.signup();
  await ctx.call('POST', '/bookings', { token: u1.token, body: { lot_id: l.id, type: 'instant' } });
  const b2 = (await ctx.call('POST', '/bookings', { token: u2.token, body: { lot_id: l.id, type: 'instant' } })).body;
  await ctx.call('POST', `/bookings/${b2.id}/check-in`, { token: u2.token, body: { lat: l.lat, lng: l.lng } });

  const occ = await ctx.call('GET', `/admin/lots/${l.id}/occupancy`, { token: admin.token });
  assert.deepEqual(occ.body.slots.map((s) => s.state), ['held', 'occupied', 'free']);
  assert.equal(occ.body.slots[1].plate_number, 'DHAKA METRO GA 11-1234');

  const lots = await ctx.call('GET', '/admin/lots', { token: admin.token });
  const row = lots.body.lots.find((x) => x.id === l.id);
  assert.deepEqual({ t: row.total_slots, o: row.occupied_slots, a: row.available_slots }, { t: 3, o: 2, a: 1 });

  const bookings = await ctx.call('GET', '/admin/bookings', { token: admin.token });
  assert.ok(bookings.body.bookings.some((b) => b.lot_name === 'Monitor Lot' && b.status === 'active'));
  const onlyHeld = await ctx.call('GET', '/admin/bookings', { token: admin.token, query: { status: 'held' } });
  assert.ok(onlyHeld.body.bookings.every((b) => b.status === 'held'));

  const payments = await ctx.call('GET', '/admin/payments', { token: admin.token });
  assert.ok(payments.body.payments.length >= 3);
  const p = payments.body.payments[0];
  for (const k of ['amount', 'method', 'status', 'full_name', 'phone', 'lot_name', 'receipt_no']) assert.ok(k in p, k);
  const stats = await ctx.call('GET', '/admin/stats', { token: admin.token });
  assert.ok(stats.body.revenue_total >= 120);
});

test('SSLCommerz gateway callback: an unverifiable callback never marks anything paid', async () => {
  const r = await ctx.call('POST', '/payments/sslcommerz/ipn', { body: { val_id: 'fake', tran_id: 'x', status: 'VALID' } });
  assert.equal(r.status, 200);
  assert.equal(r.body.ok, false); // mock provider cannot verify, so nothing is settled
});
