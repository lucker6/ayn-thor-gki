#!/usr/bin/env bash
# Build vkd3d-proton with armada's Turnip patches (feature level 12_2 granted on Turnip with caps
# reported as supported; fair scheduling for UE5 Nanite) and pack two Winlator contents (.wcp =
# tar.zst with profile.json, system32/, syswow64/): x64 + x86, and ARM64EC (arm64x) + x86.
# Toolchain as in vkd3d-proton's artifacts.yml (Arch Linux container: mingw-w64-gcc, glslang,
# wine for widl; llvm-mingw for arm64x).
# Usage: build.sh <outdir>   (inside archlinux:base-devel in CI)
set -euo pipefail
OUT=$(realpath -m "${1:?outdir}")
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=SOURCES
. "$HERE/SOURCES"
W=${RUNNER_TEMP:-/tmp}/vkd3d
rm -rf "$W"; mkdir -p "$W" "$OUT"

curl -fsSL -o "$W/llvm-mingw.tar.xz" "$LLVM_MINGW_URL"
echo "$LLVM_MINGW_SHA256  $W/llvm-mingw.tar.xz" | sha256sum -c
mkdir -p "$W/llvm-mingw"
tar -C "$W/llvm-mingw" -xf "$W/llvm-mingw.tar.xz" --strip-components=1
export PATH="$PATH:$W/llvm-mingw/bin"

git init -q "$W/src"
cd "$W/src"
git fetch -q --depth=1 "$VKD3D_REPO" "$VKD3D_COMMIT"
git checkout -q --detach FETCH_HEAD
[ "$(git rev-parse HEAD)" = "$VKD3D_COMMIT" ]
git submodule update -q --init --recursive
git submodule status --recursive

echo "$ARMADA_PATCHES" | while read -r sum name; do
  [ -n "$name" ] || continue
  curl -fsSL -o "$W/$name" \
    "https://raw.githubusercontent.com/armada-os/armada/$ARMADA_COMMIT/packages/armada-proton/patches/vkd3d-proton/$name"
  echo "$sum  $W/$name" | sha256sum -c --quiet
  git apply "$W/$name"
  echo "applied $name"
done
grep -q granted_feature_level libs/vkd3d/device.c
# commit the patches so the build runs on a clean tree that records them
git -c user.name=ci -c user.email=ci@localhost commit -q -am "armada patches"

VER=${VKD3D_TAG#v}-thor
./package-release.sh "$VER" "$W/build" --no-package --build-arm64x
B=$W/build/vkd3d-proton-$VER
for a in x64 x86 arm64x; do
  for f in d3d12.dll d3d12core.dll; do test -s "$B/$a/$f" || { echo "missing $a/$f" >&2; exit 1; }; done
done

wcp() {  # name system32-dir versionName description
  local d=$W/wcp-$1
  mkdir -p "$d/system32" "$d/syswow64"
  cp "$B/$2/d3d12.dll" "$B/$2/d3d12core.dll" "$d/system32/"
  cp "$B/x86/d3d12.dll" "$B/x86/d3d12core.dll" "$d/syswow64/"
  cat > "$d/profile.json" <<JSON
{
  "type": "VKD3D",
  "versionName": "$3",
  "versionCode": 32,
  "description": "$4",
  "files": [
    {"source": "system32/d3d12.dll", "target": "\${system32}/d3d12.dll"},
    {"source": "system32/d3d12core.dll", "target": "\${system32}/d3d12core.dll"},
    {"source": "syswow64/d3d12.dll", "target": "\${syswow64}/d3d12.dll"},
    {"source": "syswow64/d3d12core.dll", "target": "\${syswow64}/d3d12core.dll"}
  ]
}
JSON
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$d/profile.json"
  tar -C "$d" --sort=name --owner=0 --group=0 --numeric-owner --use-compress-program='zstd -19' \
    -cf "$OUT/$1.wcp" profile.json system32 syswow64
}
DESC="vkd3d-proton $VKD3D_TAG + armada patches (FL 12_2 on Turnip, PROTON_AUTO_FEATURE_LEVEL=0 turns it off; UE5 Nanite fair scheduling). Unofficial test build, ayn-thor-gki"
wcp "vkd3d-proton-$VER-x64" x64 "$VER" "$DESC"
wcp "vkd3d-proton-$VER-arm64ec" arm64x "arm64ec-$VER" "$DESC"
(cd "$W/build" && tar -caf "$OUT/vkd3d-proton-$VER.tar.zst" "vkd3d-proton-$VER")
cd "$OUT" && sha256sum ./* | sed 's| \./| |' > SHA256SUMS && cat SHA256SUMS
