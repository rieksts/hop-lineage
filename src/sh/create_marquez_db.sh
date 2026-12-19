#!/usr/bin/env bash
# Creates the Marquez role and database on a native (non-Docker) PostgreSQL.
# Works on Debian, Raspberry Pi OS and macOS (Homebrew).
#
# Usage:
#   ./create_marquez_db.sh                       # prompts for the password
#   MARQUEZ_DB_PASSWORD=... ./create_marquez_db.sh
#
# Connects as the "postgres" OS user via sudo when that user exists (Debian,
# Raspberry Pi OS); otherwise as the current user, who is the database
# superuser in a Homebrew install. Override with PSQL_CMD, e.g.
#   PSQL_CMD="psql -h localhost -U postgres" ./create_marquez_db.sh
#
# The SQL is fed on stdin so the postgres user does not need read access to
# this folder (home folders are often mode 0700). The password travels on
# stdin too, as a psql \set line, so it never appears on a command line, in
# ps output or in the sudo log.
#
# Safe to run again: the SQL creates the role and database only when they
# are missing, so no statement carrying the password can fail and end up in
# the PostgreSQL log. An existing "marquez" role keeps its password (the
# script says so). Needs psql 10 or later.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
sql_file="$script_dir/../sql/create_marquez_db.sql"

if [ -z "${MARQUEZ_DB_PASSWORD:-}" ]; then
  read -r -s -p "Password for the marquez database role: " MARQUEZ_DB_PASSWORD
  echo
fi
if [ -z "$MARQUEZ_DB_PASSWORD" ]; then
  echo "The password must not be empty." >&2
  exit 1
fi
case "$MARQUEZ_DB_PASSWORD" in
  *$'\n'* | *$'\r'*)
    echo "The password must not contain line breaks." >&2
    exit 1
    ;;
esac

if [ -n "${PSQL_CMD:-}" ]; then
  read -r -a psql_cmd <<< "$PSQL_CMD"
elif id postgres > /dev/null 2>&1; then
  psql_cmd=(sudo -u postgres psql)
else
  psql_cmd=(psql -d postgres)
fi

# In a single-quoted psql meta-command argument, '' is a quote and \\ a
# backslash. printf is a shell builtin, so the value is not passed as an
# argument to any program. The quote is held in a variable because bash 3.2
# (macOS) keeps the backslashes of \'\' in a replacement string.
q="'"
escaped="${MARQUEZ_DB_PASSWORD//\\/\\\\}"
escaped="${escaped//$q/$q$q}"
{
  printf "\\set marquez_password '%s'\n" "$escaped"
  cat "$sql_file"
} | "${psql_cmd[@]}" -v ON_ERROR_STOP=1
