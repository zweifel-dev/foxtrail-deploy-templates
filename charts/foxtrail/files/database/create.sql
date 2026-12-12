-- Creates Foxtrail's database, its two roles and DevLake's schema on
-- PostgreSQL 16. Run it once with psql as your administrator (on RDS, the
-- master user) against the "postgres" database, giving the two passwords as
-- psql variables so they are never written in a file:
--
--   psql "host=<your-db-host> dbname=postgres user=<admin> sslmode=require" \
--     -v foxtrail_password='<password for foxtrail>' \
--     -v devlake_password='<password for foxtrail_devlake>' \
--     -f database/create.sql
--
-- Running it again changes nothing except the two passwords, which it sets
-- to the values given.
--
-- What it creates:
--   role foxtrail          logs in; owns database foxtrail. Foxtrail creates
--                          its own schemas and tables there at each start.
--   role foxtrail_devlake  logs in; owns schema devlake in database foxtrail,
--                          where DevLake creates and migrates its tables.
--   foxtrail is a member of foxtrail_devlake, so Foxtrail's delivery sync
--   can read DevLake's tables.
--
-- On PostgreSQL 16 a user that is not a superuser (such as the RDS master
-- user) may create a database or schema owned by another role only when it
-- may SET ROLE to that role. The script therefore makes the user running it a
-- member of both roles. That membership is not needed after the script has
-- run; you may revoke it with
--   REVOKE foxtrail, foxtrail_devlake FROM <admin>;

\set ON_ERROR_STOP on

\if :{?foxtrail_password}
\else
  \echo 'Give the password for role foxtrail: -v foxtrail_password=...'
  \quit
\endif
\if :{?devlake_password}
\else
  \echo 'Give the password for role foxtrail_devlake: -v devlake_password=...'
  \quit
\endif

-- The two roles: created when missing, their passwords set either way.
SELECT format('CREATE ROLE foxtrail LOGIN PASSWORD %L', :'foxtrail_password')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'foxtrail') \gexec
SELECT format('ALTER ROLE foxtrail LOGIN PASSWORD %L', :'foxtrail_password') \gexec
SELECT format('CREATE ROLE foxtrail_devlake LOGIN PASSWORD %L', :'devlake_password')
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'foxtrail_devlake') \gexec
SELECT format('ALTER ROLE foxtrail_devlake LOGIN PASSWORD %L', :'devlake_password') \gexec

-- Lets a user that is not a superuser create objects owned by the two roles
-- (see above). Skipped for a superuser, which needs no membership.
SELECT format('GRANT foxtrail, foxtrail_devlake TO %I', current_user)
 WHERE NOT (SELECT rolsuper FROM pg_roles WHERE rolname = current_user) \gexec

-- The database, owned by foxtrail.
SELECT 'CREATE DATABASE foxtrail OWNER foxtrail'
 WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'foxtrail') \gexec

GRANT CONNECT ON DATABASE foxtrail TO foxtrail, foxtrail_devlake;

-- Optional: let nobody else connect. Grant CONNECT to your own administrator
-- first, or you lock yourself out of the database:
--   GRANT CONNECT ON DATABASE foxtrail TO <admin>;
--   REVOKE CONNECT ON DATABASE foxtrail FROM PUBLIC;

\connect foxtrail

-- DevLake's schema, owned by foxtrail_devlake. DevLake connects with
-- search_path=devlake and creates its tables here.
CREATE SCHEMA IF NOT EXISTS devlake AUTHORIZATION foxtrail_devlake;
ALTER SCHEMA devlake OWNER TO foxtrail_devlake;

-- Foxtrail's delivery sync reads DevLake's tables.
GRANT foxtrail_devlake TO foxtrail;
