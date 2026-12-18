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

CREATE USER marquez WITH PASSWORD :'marquez_password';
CREATE DATABASE marquez OWNER marquez;
GRANT ALL PRIVILEGES ON DATABASE marquez TO marquez;
