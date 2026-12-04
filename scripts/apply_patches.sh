#!/usr/bin/env bash
# Apply a vendored patch set to the kernel tree after verifying its checksums.
# Usage: apply_patches.sh <kernel-src> <patch dir with SHA256SUMS>
# Patches are applied in SHA256SUMS order; any checksum or apply failure aborts.
set -euo pipefail

KSRC="${1:?kernel source dir}"
PDIR="$(realpath "${2:?patch dir}")"

[ -s "$PDIR/SHA256SUMS" ] || { echo "ERROR: $PDIR/SHA256SUMS missing" >&2; exit 1; }
(cd "$PDIR" && sha256sum -c --strict SHA256SUMS)
while read -r _ name; do
  git -C "$KSRC" apply --check "$PDIR/$name"
  git -C "$KSRC" apply "$PDIR/$name"
  echo "[patch] applied $(basename "$PDIR")/$name"
done < "$PDIR/SHA256SUMS"
