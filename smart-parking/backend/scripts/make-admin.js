// Usage: npm run make-admin -- 01712345678   (the person must have signed up in the app first)
import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { colOf } from '../src/store.js';
import { normalizePhone } from '../src/util.js';
const db = await createDb(loadConfig());
const phone = normalizePhone(process.argv[2]);
const found = await colOf(db)('users').where('phone', '==', phone).limit(1).get();
if (found.empty) console.log(`No user with ${phone}. Sign up in the app first.`);
else { await found.docs[0].ref.update({ role: 'admin' }); console.log(`${phone} is now an admin.`); }
await db.terminate();
