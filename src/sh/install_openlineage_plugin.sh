#!/usr/bin/env bash
# Installs Hop's OpenLineage plugin (hop-tech-openlineage) from the Hop
# marketplace into an existing Hop 2.20+ installation.
# Works on Debian, Raspberry Pi OS and macOS.
#
# Usage:
#   HOP_HOME=~/hop ./install_openlineage_plugin.sh
#
# Needs internet access to the Apache/Maven repositories. Restart Hop GUI
# afterwards if it is running.
set -euo pipefail

: "${HOP_HOME:?Set HOP_HOME to the Hop installation folder}"
if [ ! -f "$HOP_HOME/hop" ]; then
  echo "No 'hop' launcher in $HOP_HOME (needs Hop 2.20 or later)." >&2
  exit 1
fi

cd "$HOP_HOME"
bash ./hop marketplace install hop-tech-openlineage
echo "OpenLineage plugin installed. Restart Hop GUI if it is running."
