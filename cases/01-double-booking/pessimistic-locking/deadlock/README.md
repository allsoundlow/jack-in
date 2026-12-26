# Deadlocks

Part of [pessimistic locking](../).

## Idea

A deadlock: two transactions, each holding a lock the other one is waiting for. Neither can move. Postgres waits `deadlock_timeout` (1s), looks for a cycle, finds it, and aborts one transaction with `ERROR: deadlock detected` (SQLSTATE `40P01`). The other one goes on.

[q1 vs q2](../) can't deadlock: q2 holds nothing while it waits. A deadlock needs a transaction that **holds some locks and waits for more**. Below are two ways that happens.

## 1. Two carts, same seats, different order

### User story

Alice and Bob open the same concert and both want seats A-1 (`id = 1`) and A-5 (`id = 5`). Alice clicks A-1, then A-5. Bob clicks A-5, then A-1. They press "Book" at the same moment. Both seats are free, so one of them should get both and the other should see "already taken". Instead, one of them gets a server error.

| Step | What the app does | Row lock |
|---|---|---|
| 1. Opens the seat map | plain `select` | no |
| 2. Clicks seats | nothing in the db, the frontend collects ids in click order | no |
| 3. Presses "Book" | re-checks the seats and reserves them: `select ... for update`, `update`, `commit` | **yes, for milliseconds** |
| 4. Pays | nothing locked, the seats are `held` until `held_until` | no |

The deadlock happens at step 3. The re-check is needed because the seat map from step 1 may be out of date. The demo skips `held` and books right away.

### What goes wrong

[`alice.sql`](alice.sql) and [`bob.sql`](bob.sql) are step 3. The app locks seats one by one, in click order:

```js
// Alice's cart: [1, 5]    Bob's cart: [5, 1]
for (const id of cart.seatIds) {
  await tx.query("select id from seats where id = $1 and status = 'available' for update", [id]);
}
```

| time | Alice | Bob |
|---|---|---|
| 0s | locks 1 | |
| 1s | | locks 5, then waits for 1 |
| 3s | waits for 5 → **cycle** | |
| 4s | `ERROR: deadlock detected` | gets 1, books both |

- **Two shared rows are needed.** If each transaction locks only one seat and nothing else, this can't happen.
- **The `pg_sleep(3)` only makes the demo reliable.** In a real app the gap between two locks is milliseconds: rare in quiet periods, likelier when many people go for the same seats.
- **Which one is aborted:** the check runs in a session that has waited 1s. Bob's check (at 2s) finds no cycle yet, Alice's (at 4s) does. Don't rely on this. Postgres gives no guarantee about which one loses.

### Fix: lock in `id` order

Lock the whole cart in one statement, sorted by `id`:

```sql
select id from seats
where id in (5, 1) and status = 'available'
order by id
for update;
```

Fewer rows than seats in the cart: `rollback` and tell the user a seat is taken.

| time | Alice | Bob |
|---|---|---|
| 0s | locks 1 | |
| 1s | | waits for 1, **holding no seats** |
| 3s | locks 5, books both, commits | |
| 3s+ | | re-checks: both seats are taken → `UPDATE 0` |

Bob can't hold 5 while he waits for 1, so there's no cycle. Bob still waits: ordering prevents *circular* waiting, not waiting. It works only if every transaction follows it.

The demo keeps two separate `select`s, so there's time to see each lock. To try the fix, in `bob.sql` comment out the cart-order `\set` lines and uncomment the sorted ones. In app code, that's sorting the ids before the loop: `seatIds.sort((a, b) => a - b)`.

### Isn't `in (...)` enough?

Almost, but it guarantees nothing. One statement still locks its rows **one by one**, in the order the query plan returns them:

| Query | Lock order | Deadlock between two of these |
|---|---|---|
| one by one, in click order | click order | easy |
| `in (5, 1) ... for update` | whatever the plan returns | unlikely, but possible |
| `in (5, 1) ... order by id for update` | always 1, 5 | no |

- **The order inside `in` doesn't matter.** `in (5, 1)` and `in (1, 5)` are the same condition.
- **The plan matters.** With seat 1 stored after seat 5 in the table (an `update` writes a new version of the row, often in another place), the same query locks in a different order:

| Plan for `in (5, 1) ... for update` | Lock order |
|---|---|
| `Seq Scan` (physical order) | 5, 1 |
| `Index Scan` on `seats_pkey` | 1, 5 |
| either one, with `order by id` | 1, 5 |

Two identical queries usually get the same plan, so the bug stays hidden until one of them doesn't. A business order (`order by` "best seats first") has the same problem: another flow may sort differently.

## 2. Two tables, through a foreign key

[`booking.sql`](booking.sql) and [`admin.sql`](admin.sql):

- **booking:** locks seat A-1, processes for 3s, marks it booked, inserts into `bookings`.
- **admin:** locks the event row (`for update`), then pulls every open seat from sale.

The `insert` never mentions `events`, but the foreign key `bookings.event_id → events(id)` checks the event row by locking it in `FOR KEY SHARE` mode. That conflicts with the admin's `FOR UPDATE`.

| time | booking | admin |
|---|---|---|
| 0s | locks seat A-1 | |
| 1s | | locks event 1, updates seats, waits for A-1 |
| 3s | `insert` → FK check waits for event 1 → **cycle** | |
| 4s | `ERROR: deadlock detected` | `UPDATE 100` (A-1 included) |

Booking locks seat → event. Admin locks event → seat. That's the same opposite order as in case 1, but across two tables, and one of the locks is hidden in a foreign key check.

### Fix: the weakest lock that does the job

In `admin.sql`, swap `for update` for `for no key update`. It still blocks other writers of the event row, but not foreign key checks. Result: the booking commits, the admin waits for A-1, then skips it: `UPDATE 99`.

| held \ requested | `FOR KEY SHARE` (FK check) |
|---|---|
| `FOR UPDATE` | waits |
| `FOR NO KEY UPDATE` | ok |

`for update` is needed only to delete the row or change its key. A plain `UPDATE` of non-key columns takes `FOR NO KEY UPDATE` by itself, so it doesn't block FK checks either.

Another fix: lock tables in one fixed order everywhere (e.g. event → seats → bookings).

## Run it

From the repo root.

**1. Two carts:**

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/pessimistic-locking/deadlock/alice.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/pessimistic-locking/deadlock/bob.sql; wait
```

Expected:

```
[alice] ERROR:  deadlock detected
        DETAIL:  Process 41831 waits for ShareLock on transaction 1682; blocked by process 41885.
                 Process 41885 waits for ShareLock on transaction 1681; blocked by process 41831.
        CONTEXT:  while locking tuple (0,51) in relation "seats"
[bob]   UPDATE 2                         ← A-1, A-5
```

With the fix: no error, Alice `UPDATE 2`, Bob `UPDATE 0`.

**2. Foreign key:**

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/pessimistic-locking/deadlock/booking.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/pessimistic-locking/deadlock/admin.sql; wait
```

Expected: booking `ERROR: deadlock detected ... while locking tuple (0,3) in relation "events"`, admin `UPDATE 100`. With the fix: booking `INSERT 0 1`, admin `UPDATE 99`.

`ShareLock on transaction` in `DETAIL`: a row lock isn't a separate object. Waiting for a row means waiting for the transaction that locked it to finish.

## Other ways it happens (not shown)

- **Seat swap / moving a group:** lock the old seats, then the new ones. Two groups moving in opposite directions deadlock, like the classic bank transfer.
- **Lock upgrade:** two transactions lock the same row `for share`, then both ask for `for update`. Each waits for the other's share lock. One row is enough. Take the strongest lock you'll need first.
- **Bulk `update` with no order:** e.g. a job releasing expired holds (`update ... where held_until < now()`). An `update` locks rows in scan order and can't take an `order by`. Lock first with `select id ... order by id for update`, then update.
- **`UNIQUE (seat_id)` on `bookings`:** two multi-row inserts with the same seats in different order wait on each other's uncommitted keys. Insert in `seat_id` order.

## Prevention

1. **One order everywhere:** lock everything in one statement, `order by id`. Never lock in the order the user clicked.
2. **Same table order everywhere:** e.g. event → seats → bookings.
3. **No locks while the user thinks:** collect choices first, then lock.
4. **Weakest mode:** `for no key update` unless you delete the row or change its key.
5. **Strongest mode first:** never upgrade from a shared lock.
6. **Retry on `40P01`:** the loser is rolled back. Retry the whole transaction, not the failed statement. `lock_timeout` is a backstop for locks held too long, not for cycles.
