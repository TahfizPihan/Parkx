-- Smart Parking schema (PostgreSQL 13+). Safe to run repeatedly.

CREATE TABLE IF NOT EXISTS users (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone           text NOT NULL UNIQUE,            -- +8801XXXXXXXXX
  full_name       text NOT NULL,
  plate_number    text NOT NULL,
  driving_license text NOT NULL,
  role            text NOT NULL DEFAULT 'driver' CHECK (role IN ('driver','admin')),
  push_token      text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  last_login_at   timestamptz
);

CREATE TABLE IF NOT EXISTS otp_codes (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone           text NOT NULL,
  code_hash       text NOT NULL,                   -- sha256(pepper:phone:code); the code itself is never stored
  pending_profile jsonb,                           -- sign-up details, used only if verification succeeds
  attempts        int  NOT NULL DEFAULT 0,
  expires_at      timestamptz NOT NULL,
  consumed_at     timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS otp_codes_phone_created ON otp_codes (phone, created_at DESC);

CREATE TABLE IF NOT EXISTS sessions (
  token_hash  text PRIMARY KEY,                    -- sha256 of the bearer token
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at  timestamptz NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS parking_lots (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name            text NOT NULL,
  address         text NOT NULL DEFAULT '',
  lat             double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lng             double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
  rate_per_block  int  NOT NULL DEFAULT 20 CHECK (rate_per_block > 0),   -- Taka
  block_minutes   int  NOT NULL DEFAULT 30 CHECK (block_minutes > 0),
  is_active       boolean NOT NULL DEFAULT true,
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS slots (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lot_id     uuid NOT NULL REFERENCES parking_lots(id) ON DELETE CASCADE,
  seq        int  NOT NULL,
  label      text NOT NULL,                        -- e.g. A-07
  is_active  boolean NOT NULL DEFAULT true,
  UNIQUE (lot_id, seq)
);

-- held      = slot locked, waiting for the driver to arrive (until hold_expires_at)
-- active    = driver checked in, meter running
-- checked_out = meter stopped, payment due
-- completed = paid
-- cancelled / expired = no charge;  cancelled_late / no_show = cancellation fee due
CREATE TABLE IF NOT EXISTS bookings (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES users(id),
  lot_id          uuid NOT NULL REFERENCES parking_lots(id),
  slot_id         uuid NOT NULL REFERENCES slots(id),
  type            text NOT NULL CHECK (type IN ('instant','prebook')),
  status          text NOT NULL CHECK (status IN
                    ('held','active','checked_out','completed','cancelled','expired','cancelled_late','no_show')),
  arrival_time    timestamptz NOT NULL,            -- now() for instant, chosen time for prebook
  hold_expires_at timestamptz NOT NULL,            -- arrival_time + 15 min
  rate_per_block  int NOT NULL,                    -- price snapshot, later price edits do not affect this booking
  block_minutes   int NOT NULL,
  checked_in_at   timestamptz,
  checked_out_at  timestamptz,
  closed_at       timestamptz,
  amount_due      int NOT NULL DEFAULT 0,          -- Taka
  paid_at         timestamptz,
  warned_at       timestamptz,                     -- "hold expires soon" notification sent
  created_at      timestamptz NOT NULL DEFAULT now()
);
-- Safety net against double allocation, independent of application code:
CREATE UNIQUE INDEX IF NOT EXISTS one_active_per_slot ON bookings (slot_id) WHERE status = 'active';
CREATE UNIQUE INDEX IF NOT EXISTS one_open_per_user  ON bookings (user_id)  WHERE status IN ('held','active');
CREATE INDEX IF NOT EXISTS bookings_slot_status ON bookings (slot_id, status);
CREATE INDEX IF NOT EXISTS bookings_user_created ON bookings (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS bookings_held_expiry ON bookings (hold_expires_at) WHERE status = 'held';

CREATE TABLE IF NOT EXISTS payments (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id    uuid NOT NULL REFERENCES bookings(id),
  user_id       uuid NOT NULL REFERENCES users(id),
  amount        int  NOT NULL CHECK (amount > 0),
  method        text NOT NULL CHECK (method IN ('bkash','nagad','card')),
  provider      text NOT NULL,
  provider_ref  text,
  status        text NOT NULL CHECK (status IN ('pending','succeeded','failed')),
  failure_reason text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  paid_at       timestamptz
);
-- At most one successful payment per booking, enforced by the database.
CREATE UNIQUE INDEX IF NOT EXISTS one_success_per_booking ON payments (booking_id) WHERE status = 'succeeded';
CREATE INDEX IF NOT EXISTS payments_created ON payments (created_at DESC);

CREATE SEQUENCE IF NOT EXISTS receipt_seq;
CREATE TABLE IF NOT EXISTS receipts (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  receipt_no  text NOT NULL UNIQUE,
  booking_id  uuid NOT NULL UNIQUE REFERENCES bookings(id),
  payment_id  uuid NOT NULL REFERENCES payments(id),
  user_id     uuid NOT NULL REFERENCES users(id),
  data        jsonb NOT NULL,                      -- frozen copy of everything shown on the receipt
  issued_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS notifications (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  booking_id  uuid REFERENCES bookings(id),
  type        text NOT NULL,
  title       text NOT NULL,
  body        text NOT NULL,
  read_at     timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS notifications_user ON notifications (user_id, created_at DESC);
