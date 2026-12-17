-- Resets case data: every seat available, no bookings. Run before each case run:
--   scripts/db.sh run cases/reset.sql

update seats
set status = 'available', held_by = NULL, held_until = NULL, version = 0;

truncate bookings restart identity;
