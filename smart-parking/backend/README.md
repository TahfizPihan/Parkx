# Backend

Node 22, Fastify 5, Firebase Firestore (via `@google-cloud/firestore`, service-account key).

```bash
npm install
cp .env.example .env     # fill FIREBASE_PROJECT_ID and FIREBASE_SERVICE_ACCOUNT
npm run seed             # 6 fictional demo lots (safe to re-run)
npm start
npm test                 # runs on the in-memory Firestore stand-in, no setup needed
npm run test:emulator    # same tests on the real Firestore emulator (needs Java 21+ and firebase-tools)
npm run make-admin -- 01XXXXXXXXX
```
No Firebase yet? `DEV_MEMORY_DB=1 npm start` runs with an in-memory database and demo lots (lost on restart, refused in production).

Dev OTP: with `SMS_PROVIDER=console` the code prints in the server log and is returned as `dev_code` (never in production).

## Data layout
Everything sits under one document, `smartparking/v1`, so it cannot collide with other apps in the same Firebase project: `users` (+ `notifications` subcollection), `phones`, `otp_codes`, `sessions`, `parking_lots`, `slots`, `bookings`, `slot_holds`, `open_bookings`, `payments`, `receipts`, `counters`. No composite indexes are needed.

Key rules live in `src/config.js` (rate, hold minutes, cancel fees, check-in radius). Slot locking is in `src/services/bookings.js`: a booking runs in a Firestore transaction that also writes the lot document, so two drivers taking the same slot collide and one retries. A `slot_holds/{slot}` document exists only while a slot is held or in use.
`POST /internal/tick` (header `x-internal-secret`) sends expiry notifications and cleans up; expiry itself is evaluated lazily so correctness does not depend on it.
