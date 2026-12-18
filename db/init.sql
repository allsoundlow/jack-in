-- Bootstraps the local dev database from scratch.
-- Run as a Postgres superuser, connected to the default "postgres" db:
--   psql -X -d postgres -f db/init.sql
--
-- WARNING: drops and recreates the database every run -> clean slate, all data lost.

\set ON_ERROR_STOP on

\set app_db       ticketmaster
\set app_user     ticketmaster
\set app_password ticketmaster

-- 1. Login role for the app. CREATE if missing, otherwise just resync password.
--    \gexec runs the query's result as SQL (no "CREATE ROLE IF NOT EXISTS" in Postgres).
SELECT CASE WHEN EXISTS (SELECT FROM pg_roles WHERE rolname = :'app_user')
  THEN format('ALTER ROLE %I WITH LOGIN PASSWORD %L',  :'app_user', :'app_password')
  ELSE format('CREATE ROLE %I WITH LOGIN PASSWORD %L', :'app_user', :'app_password')
END
\gexec

-- 2. Fresh database owned by the app role.
--    Owner => full rights on the db and (PG15+) on its "public" schema. No extra GRANTs needed.
DROP DATABASE IF EXISTS :"app_db" WITH (FORCE);  -- FORCE kicks open connections
CREATE DATABASE :"app_db" OWNER :"app_user";

-- 3. Switch into the new db and act as the app role, so it owns every table it creates.
\connect :app_db

-- pgrowlocks: lists locked rows of a table (pg_locks doesn't show row locks).
--   select * from pgrowlocks('seats');
-- Not a trusted extension, so create it as superuser, before SET ROLE.
CREATE EXTENSION IF NOT EXISTS pgrowlocks;

SET ROLE :"app_user";

\ir schema.sql
\ir seed.sql

\echo 'done:' :app_db 'ready, owner' :app_user
