#!/usr/bin/env bash
# Starts the Marquez API natively (no Docker) with a capped Java heap.
#
# Usage:
#   POSTGRES_PASSWORD=... ./start_marquez_api.sh <marquez-api.jar> <marquez.yml>
#
# <marquez.yml> is your copy of Marquez's marquez.example.yml, which reads the
# POSTGRES_* and MARQUEZ_* variables below. Set "search: enabled: false" in it
# when no OpenSearch is running.
# Heap: MARQUEZ_JAVA_OPTS, default -Xmx768m (an estimate, not a documented value).
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <marquez-api.jar> <marquez.yml>" >&2
  exit 2
fi
jar="$1"
config="$2"

: "${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD to the marquez role password}"
export POSTGRES_PASSWORD
export POSTGRES_HOST="${POSTGRES_HOST:-localhost}"
export POSTGRES_PORT="${POSTGRES_PORT:-5432}"
export POSTGRES_DB="${POSTGRES_DB:-marquez}"
export POSTGRES_USER="${POSTGRES_USER:-marquez}"
export MARQUEZ_PORT="${MARQUEZ_PORT:-5000}"
export MARQUEZ_ADMIN_PORT="${MARQUEZ_ADMIN_PORT:-5001}"

# Word splitting of MARQUEZ_JAVA_OPTS is intended (several JVM options).
# shellcheck disable=SC2086
exec java ${MARQUEZ_JAVA_OPTS:--Xmx768m} -jar "$jar" server "$config"
