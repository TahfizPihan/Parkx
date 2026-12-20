import { expireDue, warnExpiring } from './services/bookings.js';
import { colOf, deleteAll } from './store.js';

// Housekeeping. Correctness does NOT depend on this running on time (availability checks the clock itself);
// it exists so notifications go out and old documents are cleaned up.
export async function tick(db, config) {
  const col = colOf(db);
  const expired = await expireDue(db, config);
  const warned = await warnExpiring(db);
  await deleteAll(db, (await col('otp_codes').where('expires_at', '<', new Date(Date.now() - 86400e3)).limit(400).get()).docs);
  await deleteAll(db, (await col('sessions').where('expires_at', '<', new Date()).limit(400).get()).docs);
  return { expired, warned };
}
