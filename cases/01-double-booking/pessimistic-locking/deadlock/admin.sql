\set event_id 1

begin;

-- locks the event, then pulls every open seat from sale
select name
from events
where id = :event_id
for update;           -- conflicts with the FK check's FOR KEY SHARE
-- for no key update; -- fix: doesn't conflict with FOR KEY SHARE

update seats
set status = 'held', held_by = 'admin'
where event_id = :event_id
    and status = 'available';

commit;
