# Smart Parking App (Bangladesh)

> This folder lives inside the Parkx repository (merged into `main`). Workflows are in `/.github/workflows/smart-parking-*.yml`. On Render, create a Web Service by hand (Root Directory `smart-parking/backend`, Build `npm ci`, Start `node src/server.js`), or point a Blueprint at `smart-parking/render.yaml`.

Parking booking with OTP login, OpenStreetMap, live billing (Tk 20 per 30 min, rounded up), payments and an admin panel.

| Folder | What |
|---|---|
| `backend/` | Node 22 + Fastify API on Firebase Firestore, admin web page at `/admin`, tests |
| `app/` | Flutter Android app (OpenStreetMap via flutter_map) |
| `.github/workflows/` | `backend.yml` tests, `build-apk.yml` builds the APK, `tick.yml` optional 5-minute housekeeping |
| `render.yaml` | Render blueprint for free hosting |

## Status (be honest with yourself before launching)
- Backend: 39 tests pass against an in-memory stand-in for Firestore (including the concurrency test for slot locking). The same tests run against the real Firestore emulator in GitHub Actions (job `emulator`) and with `npm run test:emulator`. Not yet tried against live Firestore under heavy load.
- Flutter app: written but NOT compiled here (Flutter cannot be installed in the build sandbox). Expect small fixes on the first `flutter analyze`. The workflow will tell you.
- SMS gateway adapter and SSLCommerz adapter: written from the docs, NOT tested against live services.
- Push notifications (FCM): not wired. Notifications are stored and shown inside the app.
- Demo lots are fictional.

## Quick start (local, on your computer)
```bash
cd backend && npm install
# Quickest check, no Firebase needed (data lives in memory, demo lots are added automatically):
DEV_MEMORY_DB=1 SMS_PROVIDER=console PAYMENT_PROVIDER=mock DEV_FIXED_OTP=123456 npm start
#   -> http://localhost:3000  (admin page: /admin)
# With your own Firebase project: cp .env.example .env, fill FIREBASE_*, then npm run seed && npm start
```
Then the app: see `app/README.md`.

## Go live (free tier)
1. Database: in the Firebase console open your project -> Build -> Firestore Database -> create it (Native mode) if it does not exist. Then Project settings -> Service accounts -> Generate new private key. Keep that JSON file private.
2. Firestore rules: the server uses the admin key, so rules do not apply to it. Make sure clients cannot read or write `/smartparking/**` (the rules must end in a deny for everything not listed).
3. Backend: on Render create a Web Service (Root Directory `smart-parking/backend`, Build `npm ci`, Start `node src/server.js`). Set `FIREBASE_PROJECT_ID`, `FIREBASE_SERVICE_ACCOUNT` (paste the JSON), SMS and SSLCommerz values. Free Render sleeps after 15 min idle, so the first request is slow.
4. In GitHub repo settings add secret `API_BASE` (your Render URL). For notifications also add secret `INTERNAL_SECRET` (same value as on Render) and variable `ENABLE_TICK=true`.
5. Push to `main`: the APK appears under Actions and Releases.
6. Make yourself admin: sign up in the app, then either run `npm run make-admin -- 01XXXXXXXXX` on your computer (with the same FIREBASE_* values in `.env`), or open Firestore -> `smartparking` -> `v1` -> `users` -> your user and set `role` to `admin`. Then open `/admin`.
7. Optional demo lots: `npm run seed` (same `.env`).

Production refuses to start with console SMS, mock payments, the default OTP pepper or no INTERNAL_SECRET. That is deliberate.

## SMS
Set `SMS_PROVIDER=http`, `SMS_HTTP_URL`, `SMS_HTTP_HEADERS` (JSON) and `SMS_HTTP_BODY` (JSON template with `{to}` and `{message}`) to match your Bangladeshi gateway's API.

## Payments
`PAYMENT_PROVIDER=mock` for demos (dev only). `sslcommerz` for real bKash/card; set the store id/password (sandbox is free). Confirm with SSLCommerz that Nagad is enabled on your store.
