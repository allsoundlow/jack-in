-- Single buyer of A-1, optimistic. Runs while q1 is "thinking".
\set event_id 1

select id, label, status, version
from seats
where event_id = :event_id and label = 'A-1';

begin;

update seats
set status = 'booked', held_by = 'q2', version = version + 1
where event_id = :event_id
    and label = 'A-1'
    and version = 0                       -- the version q2 read
returning id, label, version;

commit;
