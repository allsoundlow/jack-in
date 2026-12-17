\set seat_id 1
\set event_id 1

begin;

select status
from seats
where id = :seat_id;

/** simulates app processing*/
select pg_sleep(10);

update seats
set status = 'booked',
    held_by = 'alice'
where id = :seat_id;

insert into bookings (user_id, event_id, seat_id, purchased_at)
values ('alice', :event_id, :seat_id, NOW());

commit;
