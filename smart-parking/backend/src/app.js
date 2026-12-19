import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import Fastify from 'fastify';
import formbody from '@fastify/formbody';
import { AppError } from './errors.js';
import { safeEqual } from './util.js';
import { createAuth, publicUser } from './services/auth.js';
import { createLots } from './services/lots.js';
import { createBookings } from './services/bookings.js';
import { createPayments } from './services/payments.js';
import { createNotifications } from './services/notifications.js';
import { tick } from './jobs.js';

const here = path.dirname(fileURLToPath(import.meta.url));

export async function buildApp({ db, config, sms, provider, logger = false }) {
  const app = Fastify({ logger, trustProxy: true });
  await app.register(formbody);

  const auth = createAuth({ db, config, sms });
  const lots = createLots({ db, config });
  const bookings = createBookings({ db, config });
  const payments = createPayments({ db, config, provider });
  const notifications = createNotifications({ db });

  app.setErrorHandler((err, req, reply) => {
    if (err instanceof AppError) {
      return reply.status(err.status).send({ error: { code: err.code, message: err.message, ...err.extra } });
    }
    if (err.validation || err.statusCode === 400 || err.code === 'FST_ERR_CTP_INVALID_JSON_BODY') {
      return reply.status(400).send({ error: { code: 'bad_request', message: 'The request was not valid.' } });
    }
    // Postgres "invalid input syntax for type uuid" etc. means the client sent a bad id.
    if (err.code === '22P02') return reply.status(404).send({ error: { code: 'not_found', message: 'Not found.' } });
    req.log.error(err);
    return reply.status(500).send({ error: { code: 'server_error', message: 'Something went wrong. Please try again.' } });
  });

  const bearer = (req) => (req.headers.authorization ?? '').replace(/^Bearer\s+/i, '') || null;

  async function requireUser(req) {
    const token = bearer(req);
    const user = await auth.authenticate(token);
    if (!user) throw new AppError(401, 'unauthorized', 'Please log in.');
    req.user = user;
    req.token = token;
  }
  async function requireAdmin(req) {
    await requireUser(req);
    if (req.user.role !== 'admin') throw new AppError(403, 'forbidden', 'Admins only.');
  }
  const user = { preHandler: requireUser };
  const admin = { preHandler: requireAdmin };

  app.get('/health', async () => ({ ok: true, time: new Date().toISOString() }));

  // ── auth ──
  app.post('/auth/request-otp', async (req) => auth.requestOtp(req.body ?? {}));
  app.post('/auth/verify-otp', async (req) => auth.verifyOtp(req.body ?? {}));
  app.post('/auth/logout', user, async (req) => { await auth.logout(req.token); return { ok: true }; });
  app.get('/me', user, async (req) => publicUser(req.user));
  app.patch('/me', user, async (req) => auth.updateProfile(req.user.id, { ...publicUser(req.user), ...(req.body ?? {}) }));
  app.put('/me/push-token', user, async (req) => {
    await db.query(`UPDATE users SET push_token=$2 WHERE id=$1`, [req.user.id, String(req.body?.token ?? '').slice(0, 500) || null]);
    return { ok: true };
  });

  // ── lots ──
  app.get('/lots', user, async (req) => {
    const q = req.query ?? {};
    return { lots: await lots.nearby({ lat: Number(q.lat), lng: Number(q.lng), radius_km: Number(q.radius_km) || 10 }) };
  });

  // ── bookings ──
  app.post('/bookings', user, async (req, reply) => reply.status(201).send(await bookings.create(req.user, req.body ?? {})));
  app.get('/bookings', user, async (req) => ({ bookings: await bookings.history(req.user.id) }));
  app.get('/bookings/current', user, async (req) => ({ booking: await bookings.current(req.user.id) }));
  app.get('/bookings/dues', user, async (req) => ({ bookings: await bookings.dues(req.user.id) }));
  app.get('/bookings/:id', user, async (req) => bookings.get(req.user.id, req.params.id));
  app.post('/bookings/:id/check-in', user, async (req) => bookings.checkIn(req.user.id, req.params.id, req.body ?? {}));
  app.post('/bookings/:id/checkout', user, async (req) => bookings.checkout(req.user.id, req.params.id));
  app.post('/bookings/:id/cancel', user, async (req) => bookings.cancel(req.user.id, req.params.id));
  app.get('/bookings/:id/receipt', user, async (req) => payments.receipt(req.user.id, req.params.id));

  // ── payments ──
  app.post('/payments', user, async (req) => payments.pay(req.user, req.body ?? {}));
  app.get('/payments/:id', user, async (req) => payments.status(req.user.id, req.params.id));
  app.post('/payments/sslcommerz/ipn', async (req) => payments.handleGatewayCallback(req.body ?? {}));
  app.post('/payments/sslcommerz/return', async (req, reply) => {
    const r = await payments.handleGatewayCallback(req.body ?? {});
    reply.type('text/html').send(`<!doctype html><meta name=viewport content="width=device-width"><body style="font-family:sans-serif;text-align:center;padding:48px">
      <h2>${r.ok ? 'Payment received' : 'Payment not completed'}</h2><p>You can close this page and return to the app.</p></body>`);
  });

  // ── notifications ──
  app.get('/notifications', user, async (req) => ({ notifications: await notifications.list(req.user.id) }));
  app.post('/notifications/read', user, async (req) => { await notifications.markAllRead(req.user.id); return { ok: true }; });

  // ── admin ──
  app.get('/admin/lots', admin, async () => ({ lots: await lots.adminList() }));
  app.post('/admin/lots', admin, async (req, reply) => reply.status(201).send(await lots.create(req.body ?? {})));
  app.patch('/admin/lots/:id', admin, async (req) => lots.update(req.params.id, req.body ?? {}));
  app.get('/admin/lots/:id/occupancy', admin, async (req) => lots.occupancy(req.params.id));
  app.get('/admin/bookings', admin, async (req) => ({ bookings: await bookings.adminList(req.query ?? {}) }));
  app.get('/admin/payments', admin, async (req) => ({ payments: await payments.adminList(req.query ?? {}) }));
  app.get('/admin/stats', admin, async () => payments.adminStats());

  // Admin web page (single file, no build step).
  const adminHtml = () => fs.readFileSync(path.join(here, '..', 'admin', 'index.html'), 'utf8');
  app.get('/admin', async (req, reply) => reply.type('text/html').send(adminHtml()));

  // Leaflet (map library) is bundled from npm so the admin page has no third-party script dependency.
  const leafletDir = path.join(here, '..', 'node_modules', 'leaflet', 'dist');
  const types = { '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png' };
  app.get('/admin/vendor/*', async (req, reply) => {
    const rel = String(req.params['*']);
    const ext = path.extname(rel);
    if (!/^[a-z0-9._\-/]+$/i.test(rel) || rel.includes('..') || !types[ext]) throw new AppError(404, 'not_found', 'Not found.');
    const file = path.join(leafletDir, rel);
    if (!fs.existsSync(file)) throw new AppError(404, 'not_found', 'Not found.');
    reply.header('cache-control', 'public, max-age=86400').type(types[ext]).send(fs.readFileSync(file));
  });

  // Called by a free scheduler every few minutes (see README). Also runs in-process when the server stays up.
  app.post('/internal/tick', async (req) => {
    const given = String(req.headers['x-internal-secret'] ?? '');
    if (!config.internalSecret || !safeEqual(given, config.internalSecret)) throw new AppError(403, 'forbidden', 'Forbidden.');
    return tick(db, config);
  });

  return app;
}
