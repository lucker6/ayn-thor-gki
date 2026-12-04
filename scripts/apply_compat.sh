#!/usr/bin/env bash
# Apply AYN stock-kernel compatibility changes to an ACK android13-5.15 tree.
# Usage: apply_compat.sh <kernel-src> <mode: none|mmc|full> [wakeup-include]
#   mmc  : struct mmc_host gets AYN's extra field (real ABI change, see FINDINGS.md)
#   full : mmc + wakeup.c genksyms fix (requires the include found by find_wakeup_crc.py)
set -euo pipefail

KSRC="${1:?kernel source dir}"
MODE="${2:?none|mmc|full}"
WAKEUP_INCLUDE="${3:-}"

cd "$KSRC"

apply_mmc() {
  local f=include/linux/mmc/host.h
  if grep -q 'cd_debounce_delay_ms' "$f"; then
    echo "ERROR: $f already contains cd_debounce_delay_ms" >&2; exit 1
  fi
  # AYN stock BTF: field sits between max_current_180 and caps.
  grep -qE '^\s*u32\s+max_current_180;' "$f" || { echo "ERROR: anchor max_current_180 not found" >&2; exit 1; }
  sed -i -E 's/^(\s*u32\s+max_current_180;.*)$/\1\n\tu32\t\t\tcd_debounce_delay_ms;/' "$f"
  grep -n -A1 'max_current_180;' "$f"
  echo "[compat] mmc_host: added cd_debounce_delay_ms"
}

apply_wakeup() {
  local f=drivers/base/power/wakeup.c
  [ -n "$WAKEUP_INCLUDE" ] || { echo "ERROR: full mode needs the wakeup include argument" >&2; exit 1; }
  grep -q '^#include "power.h"' "$f" || { echo "ERROR: anchor power.h not found" >&2; exit 1; }
  sed -i "0,/^#include \"power.h\"/s|^#include \"power.h\"|#include <${WAKEUP_INCLUDE}>\n&|" "$f"
  grep -n '^#include' "$f"
  echo "[compat] wakeup.c: added #include <${WAKEUP_INCLUDE}>"
}

case "$MODE" in
  none) echo "[compat] none (vanilla ACK)" ;;
  mmc)  apply_mmc ;;
  full) apply_mmc; apply_wakeup ;;
  *) echo "ERROR: unknown mode $MODE" >&2; exit 1 ;;
esac
