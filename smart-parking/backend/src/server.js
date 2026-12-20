import { loadConfig, assertProductionSafe } from './config.js';
import { createDb } from './db.js';
import { createSms } from './providers/sms.js';
import { createPaymentProvider } from './providers/payments.js';
import { buildApp } from './app.js';
import { tick } from './jobs.js';

const config = loadConfig();
assertProductionSafe(config);
const db = await createDb(config);

if (process.env.DEV_MEMORY_DB === '1') {
  const { seedDemoLots } = await import('./seedDemo.js');
  await seedDemoLots(db, config);
}

const app = await buildApp({
  db, config, sms: createSms(config), provider: createPaymentProvider(config),
  logger: { level: config.production ? 'info' : 'warn' },
});

// In-process housekeeping when the server stays awake. On a sleeping free host, use POST /internal/tick instead.
const timer = setInterval(() => tick(db, config).catch((e) => app.log.error(e)), 60_000);
timer.unref();

await app.listen({ port: config.port, host: '0.0.0.0' });
console.log(`Smart Parking API on :${config.port}  (sms=${config.sms.provider}, payments=${config.payment.provider})`);

for (const sig of ['SIGINT', 'SIGTERM']) {
  process.on(sig, async () => { clearInterval(timer); await app.close(); await db.terminate(); process.exit(0); });
}
