# Backend

Node 22, Fastify 5, PostgreSQL 16.

```bash
npm install
cp .env.example .env
npm run migrate      # creates tables
npm run seed         # 6 fictional demo lots
npm start
npm test             # needs PostgreSQL; set TEST_PG_ADMIN_URL=postgres://user:pass@host:5432/postgres
npm run make-admin -- 01XXXXXXXXX
```
Dev OTP: with `SMS_PROVIDER=console` the code prints in the server log and is returned as `dev_code` (never in production).

Key rules live in `src/config.js` (rate, hold minutes, cancel fees, check-in radius). Slot locking is in `src/services/bookings.js` (per-lot `FOR UPDATE` plus unique indexes).
`POST /internal/tick` (header `x-internal-secret`) sends expiry notifications and cleans up; expiry itself is evaluated lazily so correctness does not depend on it.
