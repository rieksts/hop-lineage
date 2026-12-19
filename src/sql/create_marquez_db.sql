-- Creates the Marquez database and role on a native (non-Docker) PostgreSQL.
-- Mirrors Marquez's docker/init-db.sh, plus an ownership change needed on
-- PostgreSQL 15+, where ordinary roles can no longer create objects in the
-- public schema of a database they do not own.
--
-- Run it with src/sh/create_marquez_db.sh, which sets the psql variable
-- marquez_password on stdin so the password is neither stored in this file
-- nor visible on a command line. By hand, in an interactive psql session as
-- the postgres superuser:
--
--   \prompt 'Password: ' marquez_password
--   \i create_marquez_db.sql
--
-- Safe to run again (needs psql 10+ for \if and \gexec). No statement that
-- carries the password may fail: PostgreSQL logs a failing statement in full
-- (log_min_error_statement defaults to ERROR), so a CREATE USER for a role
-- that already exists would write the password to the server log. The role
-- is therefore created only when it is missing; an existing role keeps its
-- password. To change it, use \password marquez in psql.

SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'marquez') AS marquez_role_exists \gset
\if :marquez_role_exists
\echo 'Role "marquez" already exists; its password was not changed.'
\else
CREATE USER marquez WITH PASSWORD :'marquez_password';
\endif

SELECT 'CREATE DATABASE marquez OWNER marquez'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'marquez') \gexec

GRANT ALL PRIVILEGES ON DATABASE marquez TO marquez;
