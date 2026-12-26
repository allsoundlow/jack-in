-- Bob's cart: the same seats, clicked in the opposite order: 5, 1.
\set event_id 1

-- cart order: deadlocks with alice.sql
\set first_seat 5
\set second_seat 1

-- fix: sorted by id, same order as alice.sql
-- \set first_seat 1
-- \set second_seat 5

begin;

select id, label
from seats
where event_id = :event_id
    and id = :first_seat
    and status = 'available'
for update;

select id, label
from seats
where event_id = :event_id
    and id = :second_seat
    and status = 'available'
for update;

-- a real app checks that both seats were locked, and rolls back if not
update seats
set status = 'booked', held_by = 'bob'
where event_id = :event_id
    and id in (:first_seat, :second_seat)
    and status = 'available'
returning id, label;

commit;
