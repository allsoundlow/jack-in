\set seat_id 1
\set event_id 1

begin;

select status
from seats
where id = :seat_id;

update seats
set status = 'booked',
    held_by = 'bob'
where id = :seat_id;

insert into bookings (user_id, event_id, seat_id, purchased_at)
values ('bob', :event_id, :seat_id, NOW());

commit;
