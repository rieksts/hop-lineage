#!/usr/bin/env bash
# Configures OpenLineage for one Hop installation (one machine = one stage)
# by setting the lineage variables in <HOP_HOME>/config/hop-config.json.
# Works on Debian, Raspberry Pi OS and macOS. Needs python3.
#
# Usage:
#   HOP_HOME=~/hop ./configure_lineage.sh <collector-url> [namespace]
#   HOP_HOME=~/hop ./configure_lineage.sh --disable
#
# Example:
#   HOP_HOME=~/hop ./configure_lineage.sh http://192.168.1.50:5000/api/v1/lineage hop-uat
#
# Why hop-config.json: in Hop 2.20 the lineage hub and the OpenLineage sink
# ignore project and environment variables; HOP_LINEAGE_ENABLED in
# hop-config.json decides whether lineage runs. The file belongs to the
# installation, not to the shared project.
# Close Hop GUI first: it may rewrite hop-config.json when it exits.
set -euo pipefail

usage="Usage: HOP_HOME=<hop folder> $0 <collector-url> [namespace] | --disable"
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "$usage" >&2
  exit 2
fi
: "${HOP_HOME:?Set HOP_HOME to the Hop installation folder}"
config="$HOP_HOME/config/hop-config.json"
if [ ! -f "$config" ]; then
  echo "Not found: $config (start Hop once to create it)." >&2
  exit 1
fi
command -v python3 > /dev/null || { echo "Missing tool: python3" >&2; exit 1; }
helper="$(cd "$(dirname "$0")" && pwd)/../python/hop_config_vars.py"

if [ "$1" = "--disable" ]; then
  if [ "$#" -ne 1 ]; then
    echo "$usage" >&2
    exit 2
  fi
  python3 -I "$helper" "$config" HOP_LINEAGE_ENABLED=N
  echo "Lineage disabled in $config"
  exit 0
fi

url="$1"
namespace="${2:-hop-samples}"
# Same rule as configure_lineage.ps1 (tests/data/collector_urls.json):
# lower-case scheme, a non-empty host[:port] without '/' or spaces, then
# exactly /api/v1/lineage.
url_rule='^https?://[^/[:space:]]+/api/v1/lineage$'
if ! [[ "$url" =~ $url_rule ]]; then
  echo "The collector URL must be http(s)://<host>:<port>/api/v1/lineage" >&2
  exit 2
fi

python3 -I "$helper" "$config" \
  HOP_LINEAGE_ENABLED=Y \
  HOP_LINEAGE_SINK_IDS=openlineage \
  "HOP_LINEAGE_OPENLINEAGE_URL=$url" \
  "HOP_LINEAGE_OPENLINEAGE_NAMESPACE=$namespace"
echo "Lineage configured in $config (original kept in $config.bak)"
