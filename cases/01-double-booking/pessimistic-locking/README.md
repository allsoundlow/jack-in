# Pessimistic locking

Fix for [double booking](../).

## Idea

A group of 4 wants seats next to each other. "4 open seats in a row" can't be written as a `where`, so the app has to read the seat map, pick a block, then write. That gap between read and write is the race from [`problem/`](../problem/).

Fix: lock the rows you read with `select ... for update`, decide while they're held, write, commit.

## The queries

- [`q1.sql`](q1.sql), a group of 4: locks the open seats in row A (`label like 'A-%'`), "picks a block" (`pg_sleep(10)`), books A-1 to A-4, commits.
- [`q2.sql`](q2.sql), another buyer: wants only A-1. Uses `lock_timeout = '20s'`.

### 1. `for update` locks every row the `select` returns

While q1 sleeps:

```sql
select modes, count(*) from pgrowlocks('seats') group by 1;
--  {"For Update"} | 10      ← A-1 … A-10, to book 4
```

- **A-9** (open, not picked): `for update nowait` → `ERROR: could not obtain lock on row`
- **B-1** (another row of seats): `for update nowait` → lock acquired

Without the `label like 'A-%'` filter, q1 locked **all 100** open seats of the event.

### 2. Locks are held until `commit` / `rollback`

q1's `select` ends at 0s, but its locks stay until it commits at ~10s. A first version of q1, without the row-A filter, rolled back at the end:

| Moment | `pgrowlocks('seats')` |
|---|---|
| after `select ... for update` | 100 × `For Update` |
| after `update` of A-1 … A-4 | 96 × `For Update` + 4 × `Update` |
| after `rollback` | 0 rows |

The only early release: `rollback to savepoint` releases locks taken after that savepoint.

### 3. A conflicting writer waits; it doesn't fail

q2 sits blocked for ~9s, then runs. Waiting is the default under every isolation level. To get an error instead:

| Option | Result |
|---|---|
| `set lock_timeout = '3s';` | `ERROR: canceling statement due to lock timeout` |
| `select ... for update nowait` | `ERROR: could not obtain lock on row` (fails at once) |
| `select ... for update skip locked` | no error, locked rows are left out |

### 4. A second group waits, then picks from what's left

Run q1 twice, 1s apart:

```
[1st] UPDATE 4                       ← books A-1 … A-4
[2nd] select … for update → 6 rows   ← waited ~9s, then: A-5 … A-10
[2nd] UPDATE 0                       ← A-1 … A-4 are no longer available
```

After the wait, Postgres re-checks the `where` against the latest version of each row (Read Committed), so the booked seats drop out. A real app would pick its block from the 6 remaining seats. Each group gets its own block and no seat is sold twice.

### 5. Plain reads aren't blocked, and only matching rows are waited on

- While q1 holds the locks, a plain `select status from seats where label = 'A-1'` returns `available` immediately.
- A statement waits only for rows that match its `where`.

### 6. Repeatable read doesn't skip the wait

The waiting session's isolation level decides what happens **after** the lock is released. The lock holder's level doesn't matter.

| q1 (holder) | then | q2 in `repeatable read` |
|---|---|---|
| only `select … for update` | commit | `UPDATE 1` |
| `update`s A-1 | commit | `ERROR: could not serialize access due to concurrent update` |
| `update`s A-1 | rollback | `UPDATE 1` |

## Run it

From the repo root:

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/pessimistic-locking/q1.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/pessimistic-locking/q2.sql; wait
```

Expected: q1 `UPDATE 4`. q2 waits ~9s, then `UPDATE 0`.

- **Repeatable read:** in `q2.sql`, swap `begin;` for the `start transaction isolation level repeatable read;` line. q2 then fails with `could not serialize access due to concurrent update`.
- **Two groups:** run `q1.sql` in both places (section 4).
- **See the locks** while q1 sleeps, from another terminal:

```sql
select modes, count(*) from pgrowlocks('seats') group by 1;    -- locked rows

select pid, pg_blocking_pids(pid), left(query, 40)             -- who waits on whom
from pg_stat_activity where wait_event_type = 'Lock';
```

`pg_locks` doesn't list locked rows. A row lock is stored in the row itself, so `pg_locks` only shows `RowShareLock` on the table. A waiting session shows up as an ungranted `transactionid` lock. `pgrowlocks` is installed by `db/init.sql`.

## Trade-offs

**Good:**
- **Works when the decision isn't a `where`:** contiguous seats, a balance checked against a daily limit, stock across several items in a bundle.
- **No retry loop:** the loser waits, then sees fresh data.

**Limits:**
- **Locks too much:** 10 seats locked to book 4. Buyers of A-5 … A-10 wait too. Without the row filter, the whole event is serialized. Keep the scope small.
- **Locks for too long:** everyone behind the lock waits for the whole transaction (10s here). Never call slow I/O, such as a payment API, while holding it.
- **Every transaction pays,** even when nobody else is booking.
- **Deadlocks:** two transactions locking the same rows in opposite order. Lock in a fixed order (`order by id`) and retry on `deadlock detected`. See [`deadlock/`](deadlock/).

## When to use

Read-decide-write where the decision runs in app code. If the rule fits in a single `where`, use a [conditional write](../conditional-write/) instead: no lock held while the app thinks.
