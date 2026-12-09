#!/usr/bin/env bash
# Replace the zstd 1.3.1 library of android13-5.15 with zstd 1.5.7 from mainline (pinned commit,
# every file verified against patches/zstd/MANIFEST), then apply the 5.15 caller/compat patch.
# With ZSTD_VERSION=1.6.0 the library (lib/zstd, include/linux/zstd*.h) is then regenerated from the
# zstd v1.6.0 release tarball (sha256 pinned) with upstream's own kernel importer
# (contrib/linux-kernel, freestanding.py), the way mainline imports zstd. The kernel wrappers,
# mem.h and lib/zstd/Makefile it produces are identical to v6.15, so the patches still apply.
# Usage: [ZSTD_VERSION=1.5.7|1.6.0] add_zstd.sh <kernel-src> [patch dir, default patches/zstd]
set -euo pipefail
export LC_ALL=C

KSRC="$(realpath "${1:?kernel source dir}")"
PDIR="$(realpath "${2:-$(dirname "$0")/../patches/zstd}")"
COMMIT=0ff41df1cb268fc69e703a08a57ee14ae967d0ca   # tag v6.15 (zstd 1.5.7)
URL=https://github.com/torvalds/linux

[ -s "$PDIR/MANIFEST" ] || { echo "ERROR: $PDIR/MANIFEST missing" >&2; exit 1; }
[ -d "$KSRC/lib/zstd" ] && grep -q 'ZSTD_initCStream' "$KSRC/include/linux/zstd.h" \
  || { echo "ERROR: $KSRC does not have the old zstd 1.3.1 library" >&2; exit 1; }

UP="$(mktemp -d)"
trap 'rm -rf "$UP"' EXIT
git -C "$UP" init -q
git -C "$UP" remote add origin "$URL"
git -C "$UP" fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
git -C "$UP" sparse-checkout set --no-cone /lib/zstd/ /include/linux/zstd.h \
  /include/linux/zstd_errors.h /include/linux/zstd_lib.h /lib/decompress_unzstd.c
git -C "$UP" -c advice.detachedHead=false checkout -q FETCH_HEAD
test "$(git -C "$UP" rev-parse HEAD)" = "$COMMIT"

# every manifest file must match its blob sha, and lib/zstd must hold no other files
n=0
while read -r sha path; do
  [ "$(git hash-object "$UP/$path")" = "$sha" ] || { echo "ERROR: $path blob mismatch" >&2; exit 1; }
  n=$((n + 1))
done < "$PDIR/MANIFEST"
extra=$(cd "$UP" && find lib/zstd -type f | sort | comm -23 - <(awk '$2 ~ /^lib\/zstd\//{print $2}' "$PDIR/MANIFEST" | sort))
[ -z "$extra" ] || { echo "ERROR: unexpected upstream files: $extra" >&2; exit 1; }
echo "[zstd] $n files verified @ $COMMIT"

rm -rf "$KSRC/lib/zstd"
while read -r _ path; do
  mkdir -p "$KSRC/$(dirname "$path")"
  cp "$UP/$path" "$KSRC/$path"
done < "$PDIR/MANIFEST"

case "${ZSTD_VERSION:-1.5.7}" in
  1.5.7) ;;
  1.6.0)
    Z16_URL=https://github.com/facebook/zstd/releases/download/v1.6.0/zstd-1.6.0.tar.gz
    Z16_SHA256=2ba599ae2a257976278e7e71e998433a387bfd18aa7b78678229fd5d84f5e9b8
    curl -fsSL -o "$UP/zstd-1.6.0.tar.gz" "$Z16_URL"
    echo "$Z16_SHA256  $UP/zstd-1.6.0.tar.gz" | sha256sum -c --quiet
    tar -C "$UP" -xzf "$UP/zstd-1.6.0.tar.gz"
    make -s -C "$UP/zstd-1.6.0/contrib/linux-kernel" libzstd
    G="$UP/zstd-1.6.0/contrib/linux-kernel/linux"
    for f in lib/zstd/Makefile lib/zstd/zstd_common_module.c lib/zstd/zstd_compress_module.c \
             lib/zstd/zstd_decompress_module.c lib/zstd/common/mem.h include/linux/zstd_errors.h; do
      cmp -s "$G/$f" "$KSRC/$f" || { echo "ERROR: 1.6.0 $f differs from v6.15, review the patches" >&2; exit 1; }
    done
    # NEON/SVE2 must stay compiled out (the kernel builds with -mgeneral-regs-only)
    ! grep -rq 'define ZSTD_ARCH_ARM' "$G/lib/zstd" || { echo "ERROR: SIMD arch macros present" >&2; exit 1; }
    rm -rf "$KSRC/lib/zstd"
    cp -r "$G/lib/zstd" "$KSRC/lib/zstd"
    cp "$G"/include/linux/zstd.h "$G"/include/linux/zstd_lib.h "$G"/include/linux/zstd_errors.h \
       "$KSRC/include/linux/"
    echo "[zstd] library regenerated from zstd v1.6.0 ($(find "$KSRC/lib/zstd" -type f | wc -l) files)"
    ;;
  *) echo "ERROR: unsupported ZSTD_VERSION=$ZSTD_VERSION" >&2; exit 1 ;;
esac
bash "$(dirname "$0")/apply_patches.sh" "$KSRC" "$PDIR"
grep -q 'config ZSTD_COMMON' "$KSRC/lib/Kconfig"
echo "[zstd] zstd $(sed -n 's/^#define ZSTD_VERSION_\(MAJOR\|MINOR\|RELEASE\) *\([0-9]*\).*/\2/p' "$KSRC/include/linux/zstd_lib.h" | paste -sd.) integrated"
