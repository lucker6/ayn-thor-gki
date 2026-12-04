#!/usr/bin/env python3
"""Collect export CRCs from Kbuild *.symversions files (LTO builds) into a
vmlinux.symvers-like file, so the device CRC gate can run without the
expensive vmlinux ThinLTO link.

Under CONFIG_LTO_CLANG, Kbuild runs genksyms per object and stores the result
as `<obj>.symversions` (lines `__crc_<sym> = 0x<crc>;`); these are exactly the
values that end up in vmlinux.symvers.
"""

import argparse
import re
import sys
from pathlib import Path

CRC_RE = re.compile(r"^\s*__crc_(\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", required=True, type=Path, help="kernel build output dir")
    ap.add_argument("--dest", required=True, type=Path, help="symvers-like output file")
    args = ap.parse_args()

    crcs: dict[str, int] = {}
    conflicts = 0
    files = 0
    for f in args.out.rglob("*.symversions"):
        # built-in.a.symversions files aggregate their members: skip, use the per-object files
        if f.name.endswith(".a.symversions"):
            continue
        files += 1
        for line in f.read_text(errors="replace").splitlines():
            m = CRC_RE.match(line)
            if not m:
                continue
            sym, crc = m.group(1), int(m.group(2), 16)
            if sym in crcs and crcs[sym] != crc:
                conflicts += 1
                print(f"WARNING: {sym} has conflicting CRCs in {f}", file=sys.stderr)
            crcs[sym] = crc

    if files == 0 or len(crcs) < 1000:
        print(f"ERROR: only {len(crcs)} CRCs from {files} files - is this an LTO build?", file=sys.stderr)
        return 2
    with args.dest.open("w") as out:
        for sym in sorted(crcs):
            out.write(f"0x{crcs[sym]:08x}\t{sym}\tvmlinux\tEXPORT_SYMBOL\t\n")
    print(f"{len(crcs)} CRCs from {files} .symversions files -> {args.dest} (conflicts: {conflicts})")
    return 1 if conflicts else 0


if __name__ == "__main__":
    sys.exit(main())
