import { expireDue, warnExpiring } from './services/bookings.js';

// Housekeeping. Correctness does NOT depend on this running on time (availability checks the clock itself);
// it exists so notifications go out and old rows are cleaned up.
export async function tick(db, config) {
  return db.tx(async (q) => {
    const expired = await expireDue(q, config);
    const warned = await warnExpiring(q);
    await q.query(`DELETE FROM otp_codes WHERE expires_at < now() - interval '1 day'`);
    await q.query(`DELETE FROM sessions WHERE expires_at < now()`);
    return { expired, warned };
  });
}
