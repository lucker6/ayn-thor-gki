#!/usr/bin/env bash
# Integrate Baseband-guard (LSM that blocks writes from root domains to firmware partitions)
# at a pinned commit. Same tree layout as upstream setup.sh (repo at <ksrc>/Baseband-guard,
# symlink security/baseband-guard), without pulling moving branches. 5.15 has DEFINE_LSM, so the
# upstream SELinux patch path is not needed. CONFIG_LSM is set by configs/bbg.fragment.
# Usage: add_bbg.sh <kernel-src> <full commit sha>
set -euo pipefail

KSRC="${1:?kernel source dir}"
COMMIT="${2:?pinned Baseband-guard commit}"
URL=https://github.com/vc-teahouse/Baseband-guard

echo "$COMMIT" | grep -qE '^[0-9a-f]{40}$' || { echo "ERROR: need a full commit SHA" >&2; exit 1; }
cd "$KSRC"
[ ! -e Baseband-guard ] || { echo "ERROR: Baseband-guard already present" >&2; exit 1; }
grep -q '#define DEFINE_LSM(lsm)' include/linux/lsm_hooks.h || { echo "ERROR: no DEFINE_LSM" >&2; exit 1; }

git clone -q --filter=blob:none --no-checkout "$URL" Baseband-guard
git -C Baseband-guard -c advice.detachedHead=false checkout -q "$COMMIT"
test "$(git -C Baseband-guard rev-parse HEAD)" = "$COMMIT"
echo "[bbg] Baseband-guard @ $COMMIT"

ln -s ../Baseband-guard security/baseband-guard
grep -q baseband-guard security/Makefile && { echo "ERROR: security/Makefile already mentions baseband-guard" >&2; exit 1; }
printf '\nobj-$(CONFIG_BBG) += baseband-guard/\n' >> security/Makefile
# source the Kconfig before the last 'endmenu' of security/Kconfig (as upstream setup.sh)
last=$(grep -n '^endmenu[[:space:]]*$' security/Kconfig | tail -n1 | cut -d: -f1)
[ -n "$last" ] || { echo "ERROR: endmenu not found in security/Kconfig" >&2; exit 1; }
sed -i "${last}i source \"security/baseband-guard/Kconfig\"" security/Kconfig
grep -c 'security/baseband-guard/Kconfig' security/Kconfig | grep -qx 1
printf 'Baseband-guard/\nsecurity/baseband-guard\n' >> .git/info/exclude
echo "[bbg] integrated"
