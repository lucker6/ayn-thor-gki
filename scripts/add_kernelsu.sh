#!/usr/bin/env bash
# Integrate KernelSU-Next as a built-in driver at a pinned commit.
# Same tree layout as upstream kernel/setup.sh (repo at <ksrc>/KernelSU-Next, symlink
# drivers/kernelsu), but without pulling moving branches.
# Usage: add_kernelsu.sh <kernel-src> <full commit sha>
set -euo pipefail

KSRC="${1:?kernel source dir}"
COMMIT="${2:?pinned KernelSU-Next commit}"
URL=https://github.com/KernelSU-Next/KernelSU-Next

echo "$COMMIT" | grep -qE '^[0-9a-f]{40}$' || { echo "ERROR: need a full commit SHA" >&2; exit 1; }
cd "$KSRC"
[ ! -e KernelSU-Next ] || { echo "ERROR: KernelSU-Next already present" >&2; exit 1; }

# Blobless clone with full commit history: Kbuild derives KSU_VERSION from 'git rev-list --count'
# and the tag from 'git describe', both must match the official build of this commit.
git clone -q --filter=blob:none --no-checkout "$URL" KernelSU-Next
git -C KernelSU-Next -c advice.detachedHead=false checkout -q "$COMMIT"
test "$(git -C KernelSU-Next rev-parse HEAD)" = "$COMMIT"
echo "[ksu] KernelSU-Next $(git -C KernelSU-Next describe --tags --abbrev=0) @ $COMMIT," \
     "rev-list count $(git -C KernelSU-Next rev-list --count HEAD)"

ln -s ../KernelSU-Next/kernel drivers/kernelsu
grep -q kernelsu drivers/Makefile && { echo "ERROR: drivers/Makefile already mentions kernelsu" >&2; exit 1; }
printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
grep -q '^endmenu' drivers/Kconfig || { echo "ERROR: endmenu not found in drivers/Kconfig" >&2; exit 1; }
sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' drivers/Kconfig
grep -c 'drivers/kernelsu/Kconfig' drivers/Kconfig | grep -qx 1
# Nested repo and symlink stay untracked (setlocalversion ignores untracked files).
printf 'KernelSU-Next/\ndrivers/kernelsu\n' >> .git/info/exclude
echo "[ksu] integrated"
