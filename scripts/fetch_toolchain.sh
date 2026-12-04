#!/usr/bin/env bash
# Download a pinned AOSP Clang prebuilt into <dest>.
# Usage: fetch_toolchain.sh <clang-version e.g. r450784e> <dest-dir>
set -euo pipefail

VER="${1:?clang version, e.g. r450784e}"
DEST="${2:?destination directory}"
VER="${VER#clang-}"

BASE="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive"
# Commits are immutable, so pinning by commit pins the content.
case "$VER" in
  r450784e) COMMIT=9f759dee5cdc5f85d076c642a192f6a9232f7058 ;; # master-kernel-build-2022, Clang 14.0.7 (ACK android13-5.15 default)
  r547379|r584948|r584948b|r596125|r614150|r639965)
            COMMIT=7c8085dabc9b27aa9d9d1b7bcd0879d931255096 ;; # main-kernel-2027
  *) echo "ERROR: clang-$VER is not in the pinned list" >&2; exit 1 ;;
esac

mkdir -p "$DEST"
URL="${BASE}/${COMMIT}/clang-${VER}.tar.gz"
echo "Fetching ${URL}"
curl -fsSL --retry 6 --retry-all-errors --retry-delay 10 "$URL" -o "${DEST}.tar.gz"
sha256sum "${DEST}.tar.gz"
tar -xzf "${DEST}.tar.gz" -C "$DEST"
rm -f "${DEST}.tar.gz"
"${DEST}/bin/clang" --version | head -1
