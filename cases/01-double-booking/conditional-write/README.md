# Conditional write

Fix for [double booking](../).

## Idea

Move the check from the app into the write. The `UPDATE` changes the seat **only if it is still available**, and the booking is inserted **only if that update changed a row**. The database checks and writes in one step, on the latest version of the row, so there is no gap for another user to slip into.

## The change

Compared to [`problem/alice.sql`](../problem/alice.sql):

```sql
with reservation as (
    update seats
    set status = 'booked', held_by = 'alice'
    where id = :seat_id
        and event_id = :event_id      -- seat belongs to the requested event
        and status = 'available'      -- the guard
        and held_by is NULL
    returning id, event_id            -- the rows that were actually changed
)
insert into bookings (user_id, event_id, seat_id, purchased_at)
select 'alice', res.event_id, res.id, NOW()
from reservation res;                 -- 0 rows changed → 0 bookings inserted
```

- **The `where` is the guard.** If the seat is no longer `available`, the update matches 0 rows.
- **`returning` passes on only the changed rows.** The `insert ... select ... from reservation` then creates a booking only for those. The seat and the booking change together or not at all.

## Why it works when both run at once

| time | Alice | Bob |
|---|---|---|
| 0s | reads A-1 → `available` | |
| 0s… | *app is processing* | |
| 1s | | reads A-1 → `available` |
| 1s | | update matches (still `available`) → booking inserted, commits |
| 5s | update: `status = 'available'` is false → **0 rows**, so no booking | |

If both updates happen at exactly the same moment, the second one waits for the first one's row lock. After the first commits, Postgres re-checks the second one's `where` against the new row: it's no longer `available`, so 0 rows. Either way there is exactly one winner.

## Run it

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/conditional-write/alice.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/conditional-write/bob.sql; wait
```

Expected:

```
[bob]   INSERT 0 1     ← won
[alice] INSERT 0 0     ← lost: seat already taken
```

Result: seat 1 `booked` by bob, exactly 1 booking.

**Reading `INSERT 0 n`:** the first number is always `0` (a legacy field); the second is the number of rows inserted.

**Losing isn't an error.** Alice's `COMMIT` still succeeds. The app must check the row count (`0` means "seat taken") and tell the user.

## Trade-offs

**Good:**
- **Simple:** one statement, no explicit locks, no retry loop.
- **Short locks:** the row is locked only while the write runs, not while the user thinks.
- **Fast:** no extra round trips.

**Limits:**
- **Works only when the rule fits in a `where` on the rows being written.** Rules that span many rows, like "max 4 tickets per user" or "bookings ≤ capacity" enforced through inserts, need locks, the `serializable` isolation level, or constraints.
- **The losing check is silent.** A 0 row count is easy to ignore in app code.
- **What the user saw may be out of date.** They find out the seat is gone only when they try to book.
- **A single hot row becomes a bottleneck.** Thousands of buyers updating one row (e.g. a counter) all queue on its lock. For seats this is fine: each seat is its own row.

## When to use

Single-row state changes with a clear precondition:
- `available → booked`
- `pending → paid`
- `stock = stock - 1 where stock > 0`
- compare-and-set (`where version = :version_i_read`), the basis of optimistic locking
