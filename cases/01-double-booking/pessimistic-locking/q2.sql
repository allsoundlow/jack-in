set lock_timeout = '20s';
\set event_id 1

begin;
-- start transaction isolation level repeatable read;

update seats
set status='booked', held_by = 'q2'
where event_id = :event_id
    and label = 'A-1'
    and status = 'available'
returning id, label, status, held_by;

commit;

/**
* Note:
* expected error with repeatable read isolation level, after q1 commits
* ERROR:  could not serialize access due to concurrent update
*/