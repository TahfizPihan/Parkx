import crypto from 'node:crypto';
import { AppError } from './errors.js';

// Accepts 017XXXXXXXX, 8801XXXXXXXXX, +8801XXXXXXXXX (spaces and dashes ignored) -> +8801XXXXXXXXX
export function normalizePhone(input) {
  let p = String(input ?? '').replace(/[\s-]/g, '');
  if (p.startsWith('+88')) p = p.slice(3);
  else if (p.startsWith('88')) p = p.slice(2);
  if (!/^01[3-9]\d{8}$/.test(p)) {
    throw new AppError(400, 'invalid_phone', 'Enter a valid Bangladeshi mobile number, e.g. 01712345678.');
  }
  return '+88' + p;
}

export const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');

export function safeEqual(a, b) {
  const x = Buffer.from(a), y = Buffer.from(b);
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

export function haversineM(lat1, lon1, lat2, lon2) {
  const R = 6371000, rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

export function requireNumber(v, name, { min = -Infinity, max = Infinity, int = false } = {}) {
  const n = typeof v === 'string' && v.trim() !== '' ? Number(v) : v;
  if (typeof n !== 'number' || !Number.isFinite(n) || n < min || n > max || (int && !Number.isInteger(n))) {
    throw new AppError(400, 'invalid_' + name, `${name} must be ${int ? 'a whole ' : 'a '}number between ${min} and ${max}.`);
  }
  return n;
}

export function requireText(v, name, { min = 1, max = 200 } = {}) {
  const s = typeof v === 'string' ? v.trim() : '';
  if (s.length < min || s.length > max) {
    throw new AppError(400, 'invalid_' + name, `${name} must be ${min}-${max} characters.`);
  }
  return s;
}
