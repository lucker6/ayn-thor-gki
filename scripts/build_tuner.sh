#!/usr/bin/env bash
# Pack companion/thor-tuner into a KernelSU module zip. Usage: build_tuner.sh <out.zip>
set -euo pipefail
OUT="$(realpath -m "${1:?output zip}")"
cd "$(dirname "$0")/../companion/thor-tuner"
for f in service.sh uninstall.sh; do sh -n "$f"; done
rm -f "$OUT"
python3 -I - "$OUT" <<'PY'
import sys, zipfile, os
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    for name in sorted(os.listdir(".")):
        info = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
        info.external_attr = (0o755 if name.endswith(".sh") else 0o644) << 16
        z.writestr(info, open(name, "rb").read(), zipfile.ZIP_DEFLATED)
PY
sha256sum "$OUT"
