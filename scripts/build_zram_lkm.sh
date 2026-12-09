#!/usr/bin/env bash
# Build the zram compressors lz4k, lz4kd (Huawei) and lz4k_oplus (OPPO) from misaka5202/zram-lkm
# (pinned tag v0.1.7, GPL-2.0 sources) as out-of-tree modules against THIS kernel build, so they
# carry real symbol versions (the zram-lkm release modules have an empty __versions table).
# For a manual zram test only: insmod, then "lz4k"/"lz4kd" in comp_algorithm.
# Usage: build_zram_lkm.sh <kernel-src> <kernel-out> <outdir>    (after the Image build in CI)
set -uo pipefail
KSRC=$(realpath "${1:?kernel source}"); KOUT=$(realpath "${2:?kernel out}"); OUT=$(realpath -m "${3:?outdir}")
COMMIT=66b26bfe0c5d66c0458eae309f184db39e3fb6fe   # tag v0.1.7
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$OUT"

git -C "$W" init -q src
git -C "$W/src" fetch -q --depth 1 https://github.com/misaka5202/zram-lkm "$COMMIT" || exit 1
git -C "$W/src" -c advice.detachedHead=false checkout -q FETCH_HEAD
[ "$(git -C "$W/src" rev-parse HEAD)" = "$COMMIT" ] || exit 1

# external modules take their symbol CRCs from $(objtree)/Module.symvers; the Image build only
# writes vmlinux.symvers (same format)
[ -s "$KOUT/Module.symvers" ] || cp "$KOUT/vmlinux.symvers" "$KOUT/Module.symvers"
make -C "$KSRC" O="$KOUT" modules_prepare > "$OUT/build.log" 2>&1 || { tail -n 40 "$OUT/build.log"; exit 1; }

ok=0
for m in lz4k lz4kd lz4k_oplus; do
  echo "=== $m" | tee -a "$OUT/build.log"
  # these vendor sources are written for C99 (declarations after statements); 5.15 builds gnu89
  # with -Werror, so only that warning class is relaxed, for these modules only
  if make -k -C "$KSRC" O="$KOUT" M="$W/src/extra/$m" -j"$(nproc)" \
       KCFLAGS="${KCFLAGS:-} -Wno-declaration-after-statement" modules >> "$OUT/build.log" 2>&1 \
     && [ -f "$W/src/extra/$m/$m.ko" ]; then
    ko="$W/src/extra/$m/$m.ko"
    # llvm-readelf prints hex rows as "0x00000000 ...", GNU readelf indents them
    nver=$(llvm-readelf -x __versions "$ko" 2>/dev/null | grep -c '^ *0x[0-9a-f]\{8\} ')
    [ "$nver" -gt 0 ] || { echo "$m: no __versions section" | tee -a "$OUT/build.log"; continue; }
    llvm-strip --strip-debug -o "$OUT/$m.ko" "$ko"
    { echo "# $m"; llvm-nm -u "$ko" | awk '{print $2}' | sort -u; } >> "$OUT/undefined_symbols.txt"
    echo "$m: OK ($(modinfo -F vermagic "$OUT/$m.ko" 2>/dev/null))" | tee -a "$OUT/build.log"
    ok=$((ok + 1))
  else
    echo "$m: FAILED" | tee -a "$OUT/build.log"
    grep -E 'error:|warning:' "$OUT/build.log" | tail -n 20
  fi
done
(cd "$OUT" && sha256sum ./*.ko > SHA256SUMS 2>/dev/null; cat SHA256SUMS)
[ "$ok" -gt 0 ]
