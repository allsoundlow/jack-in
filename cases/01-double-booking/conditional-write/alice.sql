\set seat_id 1
\set event_id 1

begin;

select status
from seats
where id = :seat_id;

/** simulates app processing*/
select pg_sleep(5);

with reservation as (
    update seats
    set status = 'booked',
        held_by = 'alice'
    where id = :seat_id
        and event_id = :event_id
        and status = 'available'
        and held_by is NULL
    returning id, event_id
)
insert into bookings (user_id, event_id, seat_id, purchased_at)
select 'alice', res.event_id, res.id, NOW()
from reservation res;

commit;
