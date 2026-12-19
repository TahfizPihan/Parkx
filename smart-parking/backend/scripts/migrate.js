import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { migrate } from '../src/migrate.js';
const db = createDb(loadConfig().databaseUrl);
await migrate(db);
console.log('Schema is up to date.');
await db.close();
