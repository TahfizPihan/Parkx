import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export async function migrate(db) {
  const sql = fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), 'schema.sql'), 'utf8');
  await db.query(sql);
}
