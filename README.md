# jack-in

A playground for hands-on system design practice: runnable study cases.

## Requirements

- PostgreSQL 15+ running locally (`psql` on PATH)
- Your OS user is a Postgres superuser
  - macOS / Homebrew: already true by default
  - Linux (apt/dnf): run once `sudo -u postgres createuser --superuser "$USER"`

## Setup

```sh
scripts/db.sh init   # or: psql -X -d postgres -f db/init.sql
cp .env.example .env
scripts/db.sh psql   # connect as app user
```

`init` drops and recreates the db each time, so a rerun gives a clean state.

Run a SQL file without opening an interactive session (prints each statement, stops at the first error):

```sh
scripts/db.sh run cases/reset.sql
```

## Cases

Each case is one contention problem with its fixes. Every folder has an `alice.sql` and a `bob.sql`, so `diff problem/alice.sql <fix>/alice.sql` shows exactly what a fix changes.

| Case | Fixes |
|---|---|
| [01 · Double booking](cases/01-double-booking/) | [conditional write](cases/01-double-booking/conditional-write/) |

To run a case, reset the data, then start both users (Alice first, Bob a second later):

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/problem/alice.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/problem/bob.sql; wait
```

## psql sessions: `ON_ERROR_ROLLBACK` must be `off`

**Always connect with `scripts/db.sh psql`.** It turns `ON_ERROR_ROLLBACK` off for you on every connection.

### Why

In a real app, any error inside a transaction aborts the **whole** transaction. Examples: a duplicate key, a lock timeout, a deadlock, a serialization failure. Every later statement then fails until you `ROLLBACK` and retry. Contention patterns are built around exactly this.

Many people set `\set ON_ERROR_ROLLBACK interactive` in their `~/.psqlrc`. With it, psql quietly saves a checkpoint (savepoint) before each statement you type. If a statement fails, psql undoes only that statement and the transaction keeps going. Your manual experiments would then behave differently from an app.

### How it's enforced

`scripts/db.sh psql` starts psql with `PSQLRC=db/psqlrc`. That file loads your own `~/.psqlrc` first, so you keep your display settings. Then it sets `ON_ERROR_ROLLBACK off`.

`psql -v ON_ERROR_ROLLBACK=off` does **not** work: psql reads `~/.psqlrc` after the command-line options, so the file sets the value back.

### Example

Each new terminal (session A, session B, ...) is just:

```sh
scripts/db.sh psql
```

Check it:

```
ticketmaster=> \echo :ON_ERROR_ROLLBACK
off
```

The expected behavior, where an error aborts the whole transaction:

```
ticketmaster=> begin;
BEGIN
ticketmaster=*> update seats set status = 'held' where id = 1;
UPDATE 1
ticketmaster=*> insert into bookings (user_id, event_id, seat_id) values ('u1', 1, 999);
ERROR:  insert or update on table "bookings" violates foreign key constraint "bookings_seat_id_event_id_fkey"
ticketmaster=!> select status from seats where id = 1;
ERROR:  current transaction is aborted, commands ignored until end of transaction block
ticketmaster=!> rollback;
ROLLBACK
```

With `interactive`, the `select` would have worked and the transaction would have carried on. An app can't do that.

### Connecting some other way

If you connect with plain `psql` or another tool, turn it off yourself **after** connecting:

```
ticketmaster=> \set ON_ERROR_ROLLBACK off
```

Or skip all psqlrc files with `psql -X ...`. Then it's `off`, which is psql's default.

| What     | Value          |
|----------|----------------|
| database | `ticketmaster` |
| user     | `ticketmaster` |
| password | `ticketmaster` (local dev only) |

## Files

- `db/init.sql`: entry point. Creates the role and the db, then runs the files below as the app user
- `db/schema.sql`: tables
- `db/seed.sql`: sample data
- `db/drop.sql`: removes the db and the role
- `db/psqlrc`: psql startup file for `scripts/db.sh psql` (forces `ON_ERROR_ROLLBACK off`)
- `scripts/db.sh`: shortcuts for `init`, `drop`, `psql` and `run`
- `cases/reset.sql`: shared data reset for all cases (all seats available, no bookings)
- `cases/<NN-name>/`: one problem: `README.md`, `problem/` and one folder per fix
