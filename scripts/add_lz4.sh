#!/usr/bin/env bash
# Apply the LZ4 v1.11.1 backport (patches/lz4) and verify the vendored upstream sources.
# Usage: add_lz4.sh <kernel-src> <patch dir>
set -euo pipefail
KSRC="${1:?kernel source dir}"
PDIR="$(realpath "${2:?patch dir}")"
bash "$(dirname "$0")/apply_patches.sh" "$KSRC" "$PDIR"
while read -r sha path; do
  got=$(git -C "$KSRC" hash-object "$path")
  [ "$got" = "$sha" ] || { echo "ERROR: $path is $got, expected lz4 v1.11.1 blob $sha" >&2; exit 1; }
done < "$PDIR/UPSTREAM_BLOBS"
echo "[lz4] lib/lz4/upstream verified against lz4 v1.11.1"
