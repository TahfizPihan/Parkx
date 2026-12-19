import test from 'node:test';
import assert from 'node:assert/strict';
import { billAmount, billBlocks } from '../src/billing.js';
import { normalizePhone } from '../src/util.js';

const min = (m, s = 0) => m * 60 + s;

test('billing rounds UP to the next 30-minute block at 20 Taka', () => {
  const cases = [
    [0, 20], [1, 20], [min(1), 20], [min(30), 20],   // 1-30 min = 20
    [min(30, 1), 40], [min(31), 40], [min(60), 40],  // 31-60 min = 40
    [min(60, 1), 60], [min(61), 60], [min(90), 60],  // 61-90 min = 60
    [min(91), 80], [min(24 * 60), 960],
  ];
  for (const [seconds, taka] of cases) assert.equal(billAmount(seconds), taka, `${seconds}s`);
});

test('billing never goes below one block and ignores negative time', () => {
  assert.equal(billBlocks(-50), 1);
  assert.equal(billBlocks(0), 1);
});

test('billing uses a lot-specific rate and block length', () => {
  assert.equal(billAmount(min(61), 30, 60), 60); // 61 min with 60-min blocks = 2 blocks of 30
});

test('phone numbers are normalised and invalid ones rejected', () => {
  for (const p of ['01712345678', '+8801712345678', '8801712345678', '017 1234-5678']) {
    assert.equal(normalizePhone(p), '+8801712345678');
  }
  for (const bad of ['', '12345', '0171234567', '02712345678', '01212345678', 'abc']) {
    assert.throws(() => normalizePhone(bad), (e) => e.code === 'invalid_phone', bad);
  }
});
