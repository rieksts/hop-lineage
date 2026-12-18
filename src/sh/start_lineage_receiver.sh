#!/usr/bin/env bash
# Starts the minimal OpenLineage receiver (no Marquez needed).
#
# Usage:
#   ./start_lineage_receiver.sh [--host 127.0.0.1] [--port 5000] [--out events]
#
# Listens on 127.0.0.1 by default. When Hop runs on another machine, open it
# to the LAN with --host 0.0.0.0 or LINEAGE_BIND_HOST=0.0.0.0 (no
# authentication: trusted networks only). Needs Python 3.12+.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
exec python3 -I "$script_dir/../python/lineage_receiver.py" "$@"
