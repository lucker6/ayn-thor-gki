#!/usr/bin/env bash
# Build Turnip (Mesa's Vulkan driver for Adreno) for Android/KGSL with armada's A740 patches and
# pack it as an AdrenoTools zip (libvulkan_freedreno.so + meta.json) for Winlator/DroidDeck/emulators.
# Android recipe (NDK r29, cross file, meson options, NDK fixes) from StevenMXZ/Adreno-Tools-Drivers
# build_turnip.sh @b3b32ad (GPL-3.0), without its D32S8 hang-workaround revert.
# Usage: build.sh <armada|r1> <outdir> [recovery]   (runs on ubuntu-24.04 in CI)
# recovery: also apply StevenMXZ's KGSL context recovery patch (from Turnip R3).
set -euo pipefail
BASE=${1:?armada or r1}; OUT=$(realpath -m "${2:?outdir}"); EXTRA=${3:-}
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=SOURCES
. "$HERE/SOURCES"
case "$BASE" in armada) MESA=$MESA_ARMADA ;; r1) MESA=$MESA_R1 ;; *) echo "unknown base $BASE" >&2; exit 2 ;; esac
W=${RUNNER_TEMP:-/tmp}/turnip-$BASE
rm -rf "$W"; mkdir -p "$W" "$OUT"

echo "== NDK"
curl -fsSL -o "$W/ndk.zip" "$NDK_URL"
sha256sum "$W/ndk.zip"
unzip -q "$W/ndk.zip" -d "$W" && rm "$W/ndk.zip"
NDK=$(echo "$W"/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin)
cver=36
for v in 36 35 34; do [ -x "$NDK/aarch64-linux-android$v-clang" ] && { cver=$v; break; }; done
[ -x "$NDK/aarch64-linux-android$cver-clang" ] || { echo "no NDK clang" >&2; exit 1; }

echo "== Mesa $MESA"
git init -q "$W/mesa"
git -C "$W/mesa" fetch -q --depth=1 "$MESA_REPO" "$MESA"
git -C "$W/mesa" checkout -q --detach FETCH_HEAD
[ "$(git -C "$W/mesa" rev-parse HEAD)" = "$MESA" ]

echo "== armada patches @$ARMADA_COMMIT"
mkdir -p "$W/patches"
echo "$ARMADA_PATCHES" | while read -r sum name; do
  [ -n "$name" ] || continue
  curl -fsSL -o "$W/patches/$name" \
    "https://raw.githubusercontent.com/armada-os/armada/$ARMADA_COMMIT/packages/armada-turnip/patches/$name"
  echo "$sum  $W/patches/$name" | sha256sum -c --quiet
done
cd "$W/mesa"
for p in "$W"/patches/*.patch; do
  out=$(patch -p1 --fuzz=3 --no-backup-if-mismatch -i "$p") || { echo "$out"; echo "FAILED: $p" >&2; exit 1; }
  echo "$(basename "$p"): $(echo "$out" | grep -c 'with fuzz') hunk(s) with fuzz"
  echo "$out" | grep 'with fuzz' || true
done
if [ "$EXTRA" = recovery ]; then
  curl -fsSL -o "$W/kgsl-recovery.patch" \
    "https://raw.githubusercontent.com/StevenMXZ/Adreno-Tools-Drivers/$STEVEN_COMMIT/patches/a6xx/0002-kgsl-context-recovery.patch"
  echo "$KGSL_RECOVERY_SHA256  $W/kgsl-recovery.patch" | sha256sum -c --quiet
  git apply "$W/kgsl-recovery.patch"
  echo "applied KGSL context recovery (StevenMXZ $STEVEN_COMMIT)"
fi
if find . -name '*.rej' | grep -q .; then find . -name '*.rej'; exit 1; fi

echo "== NDK fixes (StevenMXZ apply_android_ndk_fixes)"
sed -i 's/typedef const native_handle_t\* buffer_handle_t;/typedef void* buffer_handle_t;/g' include/android_stub/cutils/native_handle.h
sed -i 's/, hnd->handle/, (void *)hnd->handle/g' src/util/u_gralloc/u_gralloc_fallback.c
sed -i -E 's/([a-z_]+)->handle->/((const native_handle_t *)\1->handle)->/g' src/vulkan/runtime/vk_android.c
sed -i 's/anb->handle->/((const native_handle_t *)anb->handle)->/g' src/vulkan/runtime/vk_android.c
sed -i "/-Werror=gnu-empty-initializer/d" meson.build
grep -q 'typedef void\* buffer_handle_t;' include/android_stub/cutils/native_handle.h

cat > android-aarch64.txt <<CROSS
[binaries]
ar = '$NDK/llvm-ar'
c = ['$NDK/aarch64-linux-android$cver-clang']
cpp = ['$NDK/aarch64-linux-android$cver-clang++', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '--start-no-unused-arguments', '-static-libstdc++', '--end-no-unused-arguments']
c_ld = '$NDK/ld.lld'
cpp_ld = '$NDK/ld.lld'
strip = '$NDK/llvm-strip'
pkg-config = ['env', 'PKG_CONFIG_LIBDIR=$NDK/pkg-config', '/usr/bin/pkg-config']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
CROSS
cat > native.txt <<NATIVE
[build_machine]
c = ['clang']
cpp = ['clang++']
ar = 'llvm-ar'
strip = 'llvm-strip'
c_ld = 'ld.lld'
cpp_ld = 'ld.lld'
system = 'linux'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
NATIVE
W_FLAGS="-D__ANDROID__ -Wno-error -Wno-error=gnu-empty-initializer -Wno-gnu-empty-initializer -Wno-deprecated-declarations -Wno-incompatible-pointer-types-discards-qualifiers -Wno-incompatible-pointer-types"
export CFLAGS="$W_FLAGS" CXXFLAGS="$W_FLAGS" LDFLAGS="-fuse-ld=lld"

echo "== build (NDK clang API $cver)"
meson setup build --cross-file android-aarch64.txt --native-file native.txt --prefix "$W/inst" \
  -Dbuildtype=release -Dstrip=true -Dplatforms=android -Dvideo-codecs= -Dplatform-sdk-version=36 \
  -Dandroid-stub=true -Dgallium-drivers= -Dvulkan-drivers=freedreno -Dvulkan-beta=true \
  -Dfreedreno-kmds=kgsl -Degl=disabled -Dandroid-libbacktrace=disabled
ninja -C build -k 0 install
SO=$W/inst/lib/libvulkan_freedreno.so
"$NDK/llvm-readelf" -h "$SO" | grep -q AArch64
echo "NEEDED: $("$NDK/llvm-readelf" -d "$SO" | grep NEEDED | sed 's/.*\[\(.*\)\]/\1/' | tr '\n' ' ')"
strings "$SO" | grep -m1 -E '^Mesa [0-9]'

short=${MESA:0:8}; tag=$BASE${EXTRA:+-$EXTRA}
name="Turnip A740 armada${EXTRA:++$EXTRA} (Mesa $short)"
cat > "$W/inst/lib/meta.json" <<META
{
  "schemaVersion": 1,
  "name": "$name",
  "description": "Mesa $short ($BASE base) + armada A740 patches (armada $ARMADA_COMMIT)${EXTRA:+ + StevenMXZ KGSL context recovery}, KGSL. Unofficial test build, ayn-thor-gki",
  "author": "lucker6 (patches: armada; Android recipe: StevenMXZ)",
  "packageVersion": "1",
  "vendor": "Mesa",
  "driverVersion": "Mesa-$short",
  "minApi": 28,
  "libraryName": "libvulkan_freedreno.so"
}
META
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$W/inst/lib/meta.json"
(cd "$W/inst/lib" && zip -9 -q -X "$OUT/Turnip-A740-$tag-$short.zip" libvulkan_freedreno.so meta.json)
sha256sum "$OUT"/*.zip
