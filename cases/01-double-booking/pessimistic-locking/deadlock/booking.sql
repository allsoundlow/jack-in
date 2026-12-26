\set event_id 1

begin;

-- locks seat A-1 (seats.id = 1)
select label
from seats
where event_id = :event_id
    and id = 1
    and status = 'available'
for update;

/** simulates app processing */
select pg_sleep(3);

update seats
set status = 'booked', held_by = 'alice'
where id = 1;

-- the foreign key check locks events(1) in FOR KEY SHARE mode
insert into bookings (user_id, event_id, seat_id)
values ('alice', :event_id, 1);

commit;
