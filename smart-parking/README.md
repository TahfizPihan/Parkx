# Smart Parking App (Bangladesh)

> This folder lives inside the Parkx repository on the `smart-parking` branch. Workflows are in `/.github/workflows/smart-parking-*.yml`. On Render, create a Web Service by hand (Root Directory `smart-parking/backend`, Build `npm ci`, Start `node src/server.js`), or point a Blueprint at `smart-parking/render.yaml`.

Parking booking with OTP login, OpenStreetMap, live billing (Tk 20 per 30 min, rounded up), payments and an admin panel.

| Folder | What |
|---|---|
| `backend/` | Node 22 + Fastify + PostgreSQL API, admin web page at `/admin`, tests |
| `app/` | Flutter Android app (OpenStreetMap via flutter_map) |
| `.github/workflows/` | `backend.yml` tests, `build-apk.yml` builds the APK, `tick.yml` optional 5-minute housekeeping |
| `render.yaml` | Render blueprint for free hosting |

## Status (be honest with yourself before launching)
- Backend: 39 tests pass against real PostgreSQL 16, including a concurrency test for slot locking.
- Flutter app: written but NOT compiled here (Flutter cannot be installed in the build sandbox). Expect small fixes on the first `flutter analyze`. The workflow will tell you.
- SMS gateway adapter and SSLCommerz adapter: written from the docs, NOT tested against live services.
- Push notifications (FCM): not wired. Notifications are stored and shown inside the app.
- Demo lots are fictional.

## Quick start (local, on your computer)
```bash
cd backend && npm install
cp .env.example .env              # set DATABASE_URL, DEV_FIXED_OTP=123456
npm run migrate && npm run seed
npm start                         # http://localhost:3000  (admin page: /admin)
```
Then the app: see `app/README.md`.

## Go live (free tier)
1. Database: create a free project on Neon, copy the connection string.
2. Backend: push this repo to GitHub, create a Render Blueprint from `render.yaml`, paste `DATABASE_URL`, SMS and SSLCommerz values. Free Render sleeps after 15 min idle, so the first request is slow.
3. Run `npm run migrate` once (Render shell, or locally with the Neon URL), then `npm run seed` if you want demo lots.
4. In GitHub repo settings add secret `API_BASE` (your Render URL). For notifications also add secret `INTERNAL_SECRET` (same value as on Render) and variable `ENABLE_TICK=true`.
5. Push to `main`: the APK appears under Actions and Releases.
6. Make yourself admin: sign up in the app, then `npm run make-admin -- 01XXXXXXXXX`, then open `/admin`.

Production refuses to start with console SMS, mock payments, the default OTP pepper or no INTERNAL_SECRET. That is deliberate.

## SMS
Set `SMS_PROVIDER=http`, `SMS_HTTP_URL`, `SMS_HTTP_HEADERS` (JSON) and `SMS_HTTP_BODY` (JSON template with `{to}` and `{message}`) to match your Bangladeshi gateway's API.

## Payments
`PAYMENT_PROVIDER=mock` for demos (dev only). `sslcommerz` for real bKash/card; set the store id/password (sandbox is free). Confirm with SSLCommerz that Nagad is enabled on your store.
