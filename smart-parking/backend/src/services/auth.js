import crypto from 'node:crypto';
import { AppError } from '../errors.js';
import { normalizePhone, requireText, safeEqual, sha256 } from '../util.js';

export function createAuth({ db, config, sms }) {
  const o = config.otp;
  const hashCode = (phone, code) => sha256(`${o.pepper}:${phone}:${code}`);

  function validateProfile(p) {
    return {
      full_name: requireText(p?.full_name, 'full_name', { min: 2, max: 80 }),
      plate_number: requireText(p?.plate_number, 'plate_number', { min: 4, max: 30 }).toUpperCase(),
      driving_license: requireText(p?.driving_license, 'driving_license', { min: 5, max: 20 }).toUpperCase(),
    };
  }

  return {
    // Step 1. New phone numbers must include the sign-up profile; existing users send only the phone.
    async requestOtp(body) {
      const phone = normalizePhone(body?.phone);
      const { rows: [existing] } = await db.query(`SELECT id FROM users WHERE phone=$1`, [phone]);
      if (!existing && !body?.full_name && !body?.profile) {
        // The app asks for the 4 sign-up fields only when this happens.
        throw new AppError(400, 'signup_required', 'New here? Add your name, vehicle plate and driving licence number to sign up.');
      }
      const profile = existing ? null : validateProfile(body?.profile ?? body);

      const { rows: [recent] } = await db.query(
        `SELECT count(*) FILTER (WHERE created_at > now() - interval '1 hour')::int AS last_hour,
                extract(epoch FROM (now() - max(created_at)))::float8 AS since_last
           FROM otp_codes WHERE phone=$1`, [phone]);
      if (recent.since_last !== null && recent.since_last < o.cooldownSec) {
        throw new AppError(429, 'otp_cooldown', `Please wait ${Math.ceil(o.cooldownSec - recent.since_last)} seconds before asking for a new code.`);
      }
      if (recent.last_hour >= o.maxPerHour) {
        throw new AppError(429, 'otp_limit', 'Too many codes requested. Try again in an hour.');
      }

      const code = o.devFixed || String(crypto.randomInt(0, 10 ** o.length)).padStart(o.length, '0');
      await db.query(
        `INSERT INTO otp_codes (phone, code_hash, pending_profile, expires_at)
         VALUES ($1,$2,$3, now() + make_interval(secs => $4))`,
        [phone, hashCode(phone, code), profile ? JSON.stringify(profile) : null, o.ttlSec]);

      await sms.send(phone, `Smart Parking code: ${code}. Valid ${Math.round(o.ttlSec / 60)} minutes. Do not share it.`);
      const out = { is_new_user: !existing, expires_in: o.ttlSec };
      if (!config.production && sms.name === 'console') out.dev_code = code; // convenience for development only
      return out;
    },

    // Step 2. Correct code -> session token. A user row is created here for new numbers.
    async verifyOtp(body) {
      const phone = normalizePhone(body?.phone);
      const code = String(body?.code ?? '').trim();
      if (!/^\d{6}$/.test(code)) throw new AppError(400, 'invalid_code', 'Enter the 6-digit code.');

      return db.tx(async (q) => {
        const { rows: [otp] } = await q.query(
          `SELECT * FROM otp_codes
            WHERE phone=$1 AND consumed_at IS NULL AND expires_at > now()
            ORDER BY created_at DESC LIMIT 1 FOR UPDATE`, [phone]);
        if (!otp) throw new AppError(400, 'otp_expired', 'This code has expired. Request a new one.');
        if (otp.attempts >= o.maxAttempts) throw new AppError(429, 'otp_locked', 'Too many wrong attempts. Request a new code.');

        if (!safeEqual(otp.code_hash, hashCode(phone, code))) {
          await q.query(`UPDATE otp_codes SET attempts = attempts + 1 WHERE id=$1`, [otp.id]);
          // The failed-attempt counter must survive, so return instead of throwing (throwing would roll back).
          return { failed: true, left: o.maxAttempts - otp.attempts - 1 };
        }
        await q.query(`UPDATE otp_codes SET consumed_at=now() WHERE id=$1`, [otp.id]);

        let { rows: [user] } = await q.query(`SELECT * FROM users WHERE phone=$1`, [phone]);
        if (!user) {
          const p = otp.pending_profile;
          if (!p) throw new AppError(400, 'profile_required', 'Sign-up details are missing. Start again.');
          ({ rows: [user] } = await q.query(
            `INSERT INTO users (phone, full_name, plate_number, driving_license)
             VALUES ($1,$2,$3,$4) RETURNING *`, [phone, p.full_name, p.plate_number, p.driving_license]));
        }
        await q.query(`UPDATE users SET last_login_at=now() WHERE id=$1`, [user.id]);

        const token = crypto.randomBytes(32).toString('base64url');
        await q.query(
          `INSERT INTO sessions (token_hash, user_id, expires_at) VALUES ($1,$2, now() + make_interval(days => $3))`,
          [sha256(token), user.id, config.sessionDays]);
        return { token, user: publicUser(user) };
      }).then((r) => {
        if (r.failed) throw new AppError(400, 'wrong_code', `Wrong code. ${r.left} attempt(s) left.`, { attempts_left: r.left });
        return r;
      });
    },

    async authenticate(token) {
      if (!token) return null;
      const { rows: [u] } = await db.query(
        `SELECT u.* FROM sessions s JOIN users u ON u.id = s.user_id
          WHERE s.token_hash=$1 AND s.expires_at > now()`, [sha256(token)]);
      return u ?? null;
    },

    async logout(token) {
      await db.query(`DELETE FROM sessions WHERE token_hash=$1`, [sha256(token)]);
    },

    async updateProfile(userId, body) {
      const p = validateProfile({ ...body });
      const { rows: [u] } = await db.query(
        `UPDATE users SET full_name=$2, plate_number=$3, driving_license=$4 WHERE id=$1 RETURNING *`,
        [userId, p.full_name, p.plate_number, p.driving_license]);
      return publicUser(u);
    },
  };
}

export function publicUser(u) {
  return { id: u.id, phone: u.phone, full_name: u.full_name, plate_number: u.plate_number,
           driving_license: u.driving_license, role: u.role };
}
