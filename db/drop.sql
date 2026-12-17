-- Removes everything init.sql created. Run as superuser:
--   psql -X -d postgres -f db/drop.sql

\set ON_ERROR_STOP on

DROP DATABASE IF EXISTS ticketmaster WITH (FORCE);
DROP ROLE IF EXISTS ticketmaster;
