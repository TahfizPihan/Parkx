import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { seedDemoLots } from '../src/seedDemo.js';

const config = loadConfig();
const db = await createDb(config);
const { added, existing } = await seedDemoLots(db, config);
console.log(`Seeded ${added} demo lots (${existing} already existed).`);
await db.terminate();
