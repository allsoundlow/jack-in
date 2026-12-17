-- Tables. Included by init.sql; runs as the app role inside the app db.

CREATE TABLE events (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name       text        NOT NULL,
  starts_at  timestamptz NOT NULL
);

CREATE TABLE seats (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_id    bigint NOT NULL REFERENCES events (id),
  label       text   NOT NULL,                      -- e.g. 'A-12'
  status      text   NOT NULL DEFAULT 'available'
              CHECK (status IN ('available', 'held', 'booked')),
  held_by     text,
  held_until  timestamptz,
  version     int    NOT NULL DEFAULT 0,             -- for optimistic locking
  UNIQUE (event_id, label),
  UNIQUE (id, event_id)                              -- target for bookings' composite FK
);

CREATE TABLE bookings (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id       text   NOT NULL,
  event_id      bigint NOT NULL REFERENCES events (id),
  seat_id       bigint NOT NULL,
  purchased_at  timestamptz NOT NULL DEFAULT now(),
  -- seat must belong to the same event as the booking
  FOREIGN KEY (seat_id, event_id) REFERENCES seats (id, event_id)
  -- No UNIQUE (seat_id) on purpose: lets races produce 2 bookings for 1 seat, so you can
  -- see the bug. Adding it later = a DB-level fix (second insert fails).
);
