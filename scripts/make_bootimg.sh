#!/usr/bin/env bash
# Build a boot.img for the AYN Thor from a kernel Image, mirroring the stock layout:
# header v4, kernel only (no ramdisk), os_version 13.0.0, patch level 2024-01,
# unsigned AVB hash footer on a 96 MiB boot partition (accepted when unlocked/orange).
# Usage: make_bootimg.sh <Image> <out boot.img> <tools dir>
set -euo pipefail

IMAGE="${1:?Image}"; OUT="${2:?output boot.img}"; TOOLS="${3:?tools dir}"
MKBOOTIMG_COMMIT=d2bb0af5ba6d3198a3e99529c97eda1be0b5a093   # platform/system/tools/mkbootimg main
AVB_COMMIT=761178607206f4cb2af79ed9eec52d8cbd814adb         # platform/external/avb main
G=https://android.googlesource.com

mkdir -p "$TOOLS/mkbootimg" "$TOOLS/avb"
if [ ! -f "$TOOLS/mkbootimg/mkbootimg.py" ]; then
  curl -fsSL --retry 6 --retry-all-errors --retry-delay 10 -o "$TOOLS/mkbootimg.tar.gz" \
    "$G/platform/system/tools/mkbootimg/+archive/${MKBOOTIMG_COMMIT}.tar.gz"
  tar -xzf "$TOOLS/mkbootimg.tar.gz" -C "$TOOLS/mkbootimg"
fi
if [ ! -f "$TOOLS/avb/avbtool.py" ]; then
  curl -fsSL --retry 6 --retry-all-errors --retry-delay 10 -o "$TOOLS/avbtool.b64" \
    "$G/platform/external/avb/+/${AVB_COMMIT}/avbtool.py?format=TEXT"
  base64 -d "$TOOLS/avbtool.b64" > "$TOOLS/avb/avbtool.py"
fi

python3 -s "$TOOLS/mkbootimg/mkbootimg.py" --header_version 4 --kernel "$IMAGE" \
  --os_version 13.0.0 --os_patch_level 2024-01 --output "$OUT"
python3 -s "$TOOLS/avb/avbtool.py" add_hash_footer --image "$OUT" \
  --partition_name boot --partition_size 100663296 --rollback_index 1704067200 \
  --salt "$(sha256sum "$IMAGE" | cut -d" " -f1)" \
  --prop com.android.build.boot.os_version:13 \
  --prop com.android.build.boot.security_patch:2024-01-01

# Self-check: kernel inside boot.img must be byte-identical to the input Image.
TMP="$(mktemp -d)"
python3 -s "$TOOLS/mkbootimg/unpack_bootimg.py" --boot_img "$OUT" --out "$TMP" >/dev/null
cmp "$TMP/kernel" "$IMAGE"
rm -rf "$TMP"
python3 -s "$TOOLS/avb/avbtool.py" info_image --image "$OUT" | head -n 8
sha256sum "$OUT"
