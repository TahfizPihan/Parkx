import crypto from 'node:crypto';
import { AppError } from '../errors.js';
import { normalizePhone, requireText, safeEqual, sha256 } from '../util.js';
import { colOf, rec, recs, runTx } from '../store.js';

// Data model: users/{id}, phones/{+88017...} -> {user_id} (makes a phone number unique),
// otp_codes/{auto}, sessions/{sha256(token)}.
export function createAuth({ db, config, sms }) {
  const o = config.otp;
  const col = colOf(db);
  const hashCode = (phone, code) => sha256(`${o.pepper}:${phone}:${code}`);
  const cache = new Map(); // token hash -> { user, until }; keeps reads (and quota) down

  function validateProfile(p) {
    return {
      full_name: requireText(p?.full_name, 'full_name', { min: 2, max: 80 }),
      plate_number: requireText(p?.plate_number, 'plate_number', { min: 4, max: 30 }).toUpperCase(),
      driving_license: requireText(p?.driving_license, 'driving_license', { min: 5, max: 20 }).toUpperCase(),
    };
  }
  const userByPhone = async (phone) => recs(await col('users').where('phone', '==', phone).limit(1).get())[0] ?? null;

  return {
    // Step 1. New phone numbers must include the sign-up profile; existing users send only the phone.
    async requestOtp(body) {
      const phone = normalizePhone(body?.phone);
      const existing = await userByPhone(phone);
      if (!existing && !body?.full_name && !body?.profile) {
        // The app asks for the 4 sign-up fields only when this happens.
        throw new AppError(400, 'signup_required', 'New here? Add your name, vehicle plate and driving licence number to sign up.');
      }
      const profile = existing ? null : validateProfile(body?.profile ?? body);

      const codes = recs(await col('otp_codes').where('phone', '==', phone).get());
      const now = Date.now();
      const lastHour = codes.filter((c) => now - c.created_at.getTime() < 3600e3).length;
      const sinceLast = codes.length ? (now - Math.max(...codes.map((c) => c.created_at.getTime()))) / 1000 : null;
      if (sinceLast !== null && sinceLast < o.cooldownSec) {
        throw new AppError(429, 'otp_cooldown', `Please wait ${Math.ceil(o.cooldownSec - sinceLast)} seconds before asking for a new code.`);
      }
      if (lastHour >= o.maxPerHour) {
        throw new AppError(429, 'otp_limit', 'Too many codes requested. Try again in an hour.');
      }

      const code = o.devFixed || String(crypto.randomInt(0, 10 ** o.length)).padStart(o.length, '0');
      await col('otp_codes').doc().set({
        phone, code_hash: hashCode(phone, code), pending_profile: profile, attempts: 0, consumed_at: null,
        expires_at: new Date(now + o.ttlSec * 1000), created_at: new Date(now),
      });

      await sms.send(phone, `Smart Parking code: ${code}. Valid ${Math.round(o.ttlSec / 60)} minutes. Do not share it.`);
      const out = { is_new_user: !existing, expires_in: o.ttlSec };
      if (!config.production && sms.name === 'console') out.dev_code = code; // convenience for development only
      return out;
    },

    // Step 2. Correct code -> session token. A user is created here for new numbers.
    async verifyOtp(body) {
      const phone = normalizePhone(body?.phone);
      const code = String(body?.code ?? '').trim();
      if (!/^\d{6}$/.test(code)) throw new AppError(400, 'invalid_code', 'Enter the 6-digit code.');

      const result = await runTx(db, async (tx) => {
        const now = new Date();
        const all = recs(await tx.get(col('otp_codes').where('phone', '==', phone)));
        const otp = all.filter((c) => c.consumed_at === null && c.expires_at > now).sort((a, b) => b.created_at - a.created_at)[0];
        const phoneDoc = await tx.get(col('phones').doc(phone));
        const userSnap = phoneDoc.exists ? await tx.get(col('users').doc(phoneDoc.data().user_id)) : null; // all reads before any write
        if (!otp) throw new AppError(400, 'otp_expired', 'This code has expired. Request a new one.');
        if (otp.attempts >= o.maxAttempts) throw new AppError(429, 'otp_locked', 'Too many wrong attempts. Request a new code.');

        const otpRef = col('otp_codes').doc(otp.id);
        if (!safeEqual(otp.code_hash, hashCode(phone, code))) {
          tx.update(otpRef, { attempts: otp.attempts + 1 });
          // The failed-attempt counter must survive, so return instead of throwing (throwing would roll back).
          return { failed: true, left: o.maxAttempts - otp.attempts - 1 };
        }
        tx.update(otpRef, { consumed_at: now });

        let user = userSnap ? rec(userSnap) : null;
        if (!user) {
          const p = otp.pending_profile;
          if (!p) throw new AppError(400, 'profile_required', 'Sign-up details are missing. Start again.');
          const uref = col('users').doc();
          user = { id: uref.id, phone, full_name: p.full_name, plate_number: p.plate_number, driving_license: p.driving_license,
                   role: 'driver', push_token: null, created_at: now, last_login_at: now };
          const { id, ...data } = user;
          tx.set(uref, data);
          tx.set(col('phones').doc(phone), { user_id: uref.id });
        } else {
          tx.update(col('users').doc(user.id), { last_login_at: now });
        }

        const token = crypto.randomBytes(32).toString('base64url');
        tx.set(col('sessions').doc(sha256(token)), { user_id: user.id, expires_at: new Date(now.getTime() + config.sessionDays * 86400e3), created_at: now });
        return { token, user: publicUser(user) };
      });
      if (result.failed) throw new AppError(400, 'wrong_code', `Wrong code. ${result.left} attempt(s) left.`, { attempts_left: result.left });
      return result;
    },

    async authenticate(token) {
      if (!token) return null;
      const key = sha256(token);
      const hit = cache.get(key);
      if (hit && hit.until > Date.now()) return hit.user;
      const s = rec(await col('sessions').doc(key).get());
      if (!s || s.expires_at <= new Date()) { cache.delete(key); return null; }
      const user = rec(await col('users').doc(s.user_id).get());
      if (!user) return null;
      if (config.authCacheSec > 0) cache.set(key, { user, until: Date.now() + config.authCacheSec * 1000 });
      return user;
    },

    async logout(token) {
      const key = sha256(token);
      cache.delete(key);
      await col('sessions').doc(key).delete();
    },

    async updateProfile(userId, body) {
      const p = validateProfile({ ...body });
      await col('users').doc(userId).update(p);
      cache.clear();
      return publicUser(rec(await col('users').doc(userId).get()));
    },
  };
}

export function publicUser(u) {
  return { id: u.id, phone: u.phone, full_name: u.full_name, plate_number: u.plate_number,
           driving_license: u.driving_license, role: u.role };
}
