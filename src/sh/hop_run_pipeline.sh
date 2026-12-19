#!/usr/bin/env bash
# Runs a pipeline headless with hop-run. Lineage settings come from the Hop
# installation's hop-config.json (see configure_lineage.sh).
#
# Usage:
#   HOP_HOME=~/hop ./hop_run_pipeline.sh <pipeline.hpl> [project] [run-config]
#
# Defaults: project samples, run configuration local, heap 1 GB
# (HOP_OPTIONS; hop-run.sh only applies its own -Xmx2048m when it is empty).
# A relative pipeline path that exists from the current folder is made
# absolute, because hop-run runs from HOP_HOME. Other values (for example
# ${PROJECT_HOME}/x.hpl) are passed to hop-run unchanged.
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 3 ]; then
  echo "Usage: HOP_HOME=<hop folder> $0 <pipeline.hpl> [project] [run-config]" >&2
  exit 2
fi
pipeline="$1"
project="${2:-samples}"
run_config="${3:-local}"
: "${HOP_HOME:?Set HOP_HOME to the Hop installation folder}"
if [ ! -f "$HOP_HOME/hop-run.sh" ]; then
  echo "hop-run.sh not found in $HOP_HOME" >&2
  exit 1
fi
export HOP_OPTIONS="${HOP_OPTIONS:--Xmx1024m}"

case "$pipeline" in
  /*) ;;
  *)
    if [ -f "$pipeline" ]; then
      pipeline="$(cd "$(dirname "$pipeline")" && pwd)/$(basename "$pipeline")"
    fi
    ;;
esac

cd "$HOP_HOME"
./hop-run.sh -j "$project" -r "$run_config" -f "$pipeline"
