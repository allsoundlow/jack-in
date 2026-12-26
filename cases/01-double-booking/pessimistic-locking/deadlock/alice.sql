-- Alice's cart: seats 1, 5 (A-1, A-5). The app locks them one by one, in cart order.
\set event_id 1
\set first_seat 1
\set second_seat 5

begin;

select id, label
from seats
where event_id = :event_id
    and id = :first_seat
    and status = 'available'
for update;

/** only widens the gap between the two locks, so the demo always hits it */
select pg_sleep(3);

select id, label
from seats
where event_id = :event_id
    and id = :second_seat
    and status = 'available'
for update;

update seats
set status = 'booked', held_by = 'alice'
where event_id = :event_id
    and id in (:first_seat, :second_seat)
    and status = 'available'
returning id, label;

commit;
