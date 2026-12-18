\set event_id 1

begin;

select 
    s.label
from seats s
where s.event_id = :event_id
    and s.status = 'available'
    and s.label like 'A-%'
for update;

select pg_sleep(10);

update seats
set status = 'booked', held_by = 'q1'
where event_id = :event_id
    and label in ('A-1','A-2','A-3','A-4')
    and status = 'available'
returning id, label, status, held_by;

commit;

--   select modes, count(*) from pgrowlocks('seats') group by 1;