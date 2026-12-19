// Usage: npm run make-admin -- 01712345678   (the person must have signed up in the app first)
import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { normalizePhone } from '../src/util.js';
const db = createDb(loadConfig().databaseUrl);
const phone = normalizePhone(process.argv[2]);
const { rowCount } = await db.query(`UPDATE users SET role='admin' WHERE phone=$1`, [phone]);
console.log(rowCount ? `${phone} is now an admin.` : `No user with ${phone}. Sign up in the app first.`);
await db.close();
