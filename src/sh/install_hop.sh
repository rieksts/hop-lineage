#!/usr/bin/env bash
# Downloads Apache Hop, verifies its SHA-512 checksum, extracts it and
# installs the OpenLineage plugin. Works on Debian (x86-64, arm64),
# Raspberry Pi OS 64-bit and macOS.
#
# Usage:
#   ./install_hop.sh [parent-folder]        # default: $HOME  ->  $HOME/hop
#
# Optional variables:
#   HOP_VERSION   Hop version to install (default 2.20.0)
#   HOP_ZIP       use an already downloaded apache-hop-client-<version>.zip
#                 (its checksum is still verified)
#   HOP_SHA512    expected SHA-512 of the zip, e.g. copied from the Apache
#                 download page; skips fetching the .sha512 file, so HOP_ZIP
#                 plus HOP_SHA512 works offline
#
# The checksum comes from the same Apache servers as the zip; it detects a
# damaged download, not a compromised mirror. For that, verify the .asc
# signature against the Hop KEYS file yourself.
#
# Needs: Java 21+ (HOP_JAVA_HOME, JAVA_HOME or java on PATH), curl, unzip.
set -euo pipefail

version="${HOP_VERSION:-2.20.0}"
parent="${1:-$HOME}"
target="$parent/hop"
zip_name="apache-hop-client-$version.zip"
script_dir="$(cd "$(dirname "$0")" && pwd)"

for tool in curl unzip; do
  command -v "$tool" > /dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done

# Java 21 or later, found the same way Hop's launchers find it.
if [ -n "${HOP_JAVA_HOME:-}" ]; then
  java_cmd="$HOP_JAVA_HOME/bin/java"
elif [ -n "${JAVA_HOME:-}" ]; then
  java_cmd="$JAVA_HOME/bin/java"
else
  java_cmd="java"
fi
# The whole output is read (no head: under pipefail a SIGPIPE would fail the
# pipeline) and the line with 'version "' is used, so a "Picked up
# JAVA_TOOL_OPTIONS" line first does not matter.
java_out="$("$java_cmd" -version 2>&1)" || {
  echo "Java not found. Install a 64-bit Java 21 runtime first." >&2
  exit 1
}
java_line=""
while IFS= read -r line; do
  case "$line" in
    *'version "'*) java_line="$line"; break ;;
  esac
done <<< "$java_out"
java_major="$(printf '%s\n' "$java_line" | sed -nE 's/.*version "(1\.)?([0-9]+).*/\2/p')"
case "$java_major" in
  '' | *[!0-9]*)
    echo "Cannot read the Java version from: ${java_line:-$java_out}" >&2
    exit 1
    ;;
esac
if [ "$java_major" -lt 21 ]; then
  echo "Hop $version needs Java 21 or later; found: $java_line" >&2
  exit 1
fi
echo "Java: $java_line"

if [ -e "$target" ]; then
  echo "$target already exists; remove it or choose another parent folder." >&2
  exit 1
fi

if command -v sha512sum > /dev/null; then
  sha512() { sha512sum "$1" | cut -d ' ' -f 1; }
elif command -v shasum > /dev/null; then
  sha512() { shasum -a 512 "$1" | cut -d ' ' -f 1; }
else
  echo "Missing tool: sha512sum or shasum" >&2
  exit 1
fi

work="$(mktemp -d)"
extract=""
cleanup() {
  rm -rf "$work"
  if [ -n "$extract" ]; then rm -rf "$extract"; fi
}
trap cleanup EXIT

# Checksums from the Apache download site; current releases there, older
# ones in the archive.
fetch() { # <relative path> <output file>
  curl -fsSL -o "$2" "https://downloads.apache.org/hop/$1" ||
    curl -fsSL -o "$2" "https://archive.apache.org/dist/hop/$1"
}

if [ -n "${HOP_SHA512:-}" ]; then
  expected="$HOP_SHA512"
else
  fetch "$version/$zip_name.sha512" "$work/$zip_name.sha512"
  expected="$(cut -d ' ' -f 1 < "$work/$zip_name.sha512")"
fi
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
expected="$(lower "$expected")"
case "$expected" in
  *[!0-9a-f]* | '')
    echo "Not a SHA-512 checksum: $expected" >&2
    exit 1
    ;;
esac
if [ "${#expected}" -ne 128 ]; then
  echo "Not a SHA-512 checksum (needs 128 hex digits): $expected" >&2
  exit 1
fi

if [ -n "${HOP_ZIP:-}" ]; then
  zip_file="$HOP_ZIP"
else
  zip_file="$work/$zip_name"
  echo "Downloading $zip_name (about 400 MB)..."
  # Binaries from the Apache CDN, falling back to the archive.
  curl -fL --progress-bar -o "$zip_file" "https://dlcdn.apache.org/hop/$version/$zip_name" ||
    curl -fL --progress-bar -o "$zip_file" "https://archive.apache.org/dist/hop/$version/$zip_name"
fi

actual="$(lower "$(sha512 "$zip_file")")"
if [ "$actual" != "$expected" ]; then
  echo "SHA-512 mismatch for $zip_file; not installing." >&2
  exit 1
fi
echo "Checksum OK."

# Extract next to the target and move the result into place, so a failed
# unzip leaves no half-extracted hop folder behind.
mkdir -p "$parent"
extract="$(mktemp -d "$parent/.hop-extract.XXXXXX")"
if ! unzip -q "$zip_file" -d "$extract"; then
  echo "Extracting $zip_file failed; nothing installed." >&2
  exit 1
fi
if [ ! -d "$extract/hop" ]; then   # the archive's top folder is "hop"
  echo "$zip_file has no top-level hop folder; nothing installed." >&2
  exit 1
fi
mv "$extract/hop" "$target"
echo "Hop $version extracted to $target"

HOP_HOME="$target" bash "$script_dir/install_openlineage_plugin.sh"

echo
echo "Done. Start Hop GUI with: $target/hop-gui.sh"
echo "Next: export HOP_HOME=\"$target\"; then run configure_lineage.sh."
