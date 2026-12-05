#!/usr/bin/env bash
# Compile every Kbuild directory touched by our changes (and the directories of all .c files
# including a changed header) with make -k, so one CI run reports ALL compile errors instead
# of stopping at the first. Objects land in the normal output dir and are reused by the build.
# Usage: precheck_changed.sh <kernel-src> <kernel-out> <base commit> [make args...]
set -uo pipefail
KSRC="${1:?}"; KOUT="${2:?}"; BASE="${3:?}"; shift 3
dirs=$(
  git -C "$KSRC" diff --name-only "$BASE" HEAD | while read -r f; do
    case "$f" in
      *.c) dirname "$f" ;;
      include/*.h)
        h="${f#include/}"
        git -C "$KSRC" grep -l -e "#include <$h>" -- '*.c' | xargs -r -n1 dirname ;;
    esac
  done | sort -u | while read -r d; do
    # only directories Kbuild can descend into; skip host tools and docs
    case "$d" in tools/*|samples/*|scripts/*|Documentation/*|usr/*) continue ;; esac
    while [ "$d" != . ] && [ ! -f "$KSRC/$d/Makefile" ] && [ ! -f "$KSRC/$d/Kbuild" ]; do d=$(dirname "$d"); done
    [ "$d" != . ] && echo "$d/"
  done | sort -u
)
echo "[precheck] directories: $(echo "$dirs" | tr '\n' ' ')"
[ -n "$dirs" ] || exit 0
rc=0
# shellcheck disable=SC2086
make -C "$KSRC" O="$KOUT" -k "$@" $dirs > precheck.log 2>&1 || rc=$?
errs=$(grep -E "(error|Error)( [0-9]+)?:" precheck.log | grep -v "^make" | sort -u)
if [ "$rc" != 0 ] || [ -n "$errs" ]; then
  echo "[precheck] FAILED (make rc=$rc). All compiler errors:"
  echo "$errs"
  grep -E "\*\*\*" precheck.log | sort -u | head -40
  exit 1
fi
echo "[precheck] OK"
