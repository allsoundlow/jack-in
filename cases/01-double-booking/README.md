# 01 · Double booking

Two users try to book the same seat at the same moment. Both succeed.

## Scenario

Alice and Bob open the same concert and both pick seat **A-1** (`seats.id = 1`).
The app does the obvious thing ([`problem/`](problem/)):

1. read the seat's status
2. check in app code that it's `available` (simulated by `pg_sleep`: request handling, payment, etc.)
3. mark the seat `booked` and insert a row into `bookings`

## What goes wrong

| time | Alice | Bob |
|---|---|---|
| 0s  | reads A-1 → `available` | |
| 0s… | *app is processing* | |
| 1s  | | reads A-1 → `available` |
| 1s  | | updates seat → `booked` by bob, inserts booking, commits |
| 10s | updates seat → `booked` by alice, inserts booking, commits | |

Result:

```
 id | status | held_by          id | user_id | seat_id
----+--------+---------        ----+---------+---------
  1 | booked | alice             1 | bob     |       1
                                 2 | alice   |       1
```

- **Double booking:** 2 bookings for 1 seat. Both users were charged and both got a confirmation.
- **Lost update:** Bob's write to the seat row (`held_by = 'bob'`) was silently replaced by Alice's.

## Why the database allowed it

Every statement is valid on its own. The bug is in the gap between them:

- **The check happens in the app, on a value read earlier.** By the time Alice writes, what she read (`available`) is no longer true. This is called a *check-then-act* or *read-modify-write* race.
- **The `UPDATE` has no condition** (`where id = :seat_id`), so it overwrites whatever is there.
- **Nothing in the schema forbids two bookings for one seat** (no `UNIQUE (seat_id)`, on purpose).

Transactions (`begin`/`commit`) don't help here: each transaction is atomic, but Postgres's default isolation level (Read Committed) doesn't stop two transactions from acting on the same stale read.

## Run it

From the repo root:

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/problem/alice.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/problem/bob.sql; wait
```

Both sessions print `UPDATE 1` and `INSERT 0 1`. Then check:

```sh
scripts/db.sh psql -c "select * from bookings"
```

## Fixes

| Fix | Idea |
|---|---|
| [conditional-write](conditional-write/) | put the check into the `UPDATE` itself: `... and status = 'available'` |
| [pessimistic locking](pessimistic-locking/) | lock the rows you read (`select ... for update`), decide in app code, write, commit |
