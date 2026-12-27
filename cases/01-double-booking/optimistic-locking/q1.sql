-- Group of 4, optimistic: read versions, think WITHOUT holding locks,
-- write only if no seat changed since the read.
\set event_id 1

-- 1. Read (no transaction, no lock). Note each seat's version.
select id, label, status, version
from seats
where event_id = :event_id
    and label like 'A-%'
    and status = 'available'
order by id;

-- 2. App picks a block (A-1 … A-4). Nothing is locked meanwhile.
select pg_sleep(10);

-- 3. Write: apply only if the versions are still the ones we read (all 0 after reset).
begin;

update seats
set status = 'booked', held_by = 'q1', version = version + 1
where event_id = :event_id
    and label in ('A-1','A-2','A-3','A-4')
    and version = 0                       -- the version q1 read
returning id, label, version;

-- 4. App checks the row count. A stale version is not an error, just fewer rows.
select :ROW_COUNT = 4 as all_booked \gset
\if :all_booked
    commit;
\else
    \echo 'q1: conflict, a seat changed since the read -> rollback, re-read, retry'
    rollback;
\endif
