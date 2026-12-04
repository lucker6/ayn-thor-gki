#!/usr/bin/env python3
"""Find the source change that reproduces AYN's CRCs for drivers/base/power/wakeup.c.

BTF shows identical types, so the CRC difference must come from genksyms input only
(most likely an extra or missing #include in wakeup.c). This script re-runs the exact
preprocessor+genksyms pipeline that Kbuild used (captured from a `make V=1` log) on
variants of wakeup.c and compares the resulting CRCs with the stock module imports.

Variants: (a) add one `#include <linux/...>` before `#include "power.h"`,
          (b) remove one existing #include line.
"""

import argparse
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SRC_REL = "drivers/base/power/wakeup.c"
CRC_RE = re.compile(r"__crc_(\w+)\s*=\s*(0x[0-9a-fA-F]+)")


def extract_pipeline(log: str) -> tuple[str, str]:
    for line in log.splitlines():
        if "-D__GENKSYMS__" in line and "wakeup.c" in line and "genksyms" in line:
            m = re.search(r"(\S*clang\S*\s+-E\s.*?wakeup\.c)\s*\|\s*(\S*genksyms/genksyms\b[^|;>]*)", line)
            if m:
                return m.group(1), m.group(2).strip()
    raise SystemExit("ERROR: genksyms pipeline for wakeup.c not found in build log")


def run(cpp: str, gks: str, src_path: str, cwd: Path) -> dict[str, int] | None:
    cmd = re.sub(r"\S*" + re.escape(SRC_REL), src_path, cpp)
    cmd = re.sub(r"-Wp,-MMD,\S+", "", cmd)
    p = subprocess.run(f"{cmd} | {gks}", shell=True, cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        return None
    return {k: int(v, 16) for k, v in CRC_RE.findall(p.stdout)}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--kernel-src", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--build-log", required=True, type=Path)
    ap.add_argument("--reference", required=True, type=Path, help="device/baseline/module_crcs.txt")
    ap.add_argument("--symbols", required=True, type=Path, help="list of wakeup.c symbols to match")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    args = ap.parse_args()

    ksrc, out = args.kernel_src.resolve(), args.out.resolve()
    syms = {l.split("#")[0].strip() for l in args.symbols.read_text().splitlines()} - {""}
    target = {}
    for line in args.reference.read_text().splitlines():
        if line and not line.startswith("#"):
            s, c, *_ = line.split("\t")
            if s in syms:
                target[s] = int(c, 16)
    print(f"target symbols: {len(target)} {sorted(target)}")

    cpp, gks = extract_pipeline(args.build_log.read_text(errors="replace"))
    print(f"cpp: {cpp[:200]}...\ngenksyms: {gks}")

    src = (ksrc / SRC_REL).read_text()
    base = run(cpp, gks, str(ksrc / SRC_REL), out)
    if not base:
        raise SystemExit("ERROR: baseline pipeline failed")
    print("baseline (ACK) CRCs:", {s: hex(base.get(s, 0)) for s in sorted(target)})
    print(f"baseline matches stock: {sum(base.get(s) == c for s, c in target.items())}/{len(target)}")

    variants: list[tuple[str, str]] = []
    anchor = '#include "power.h"'
    if anchor not in src:
        raise SystemExit("ERROR: anchor not found in wakeup.c")
    existing = set(re.findall(r"^#include\s+<([^>]+)>", src, re.M))
    for root in ("include/linux", "include/trace/events", "include/soc", "include/trace/hooks"):
        for h in sorted((ksrc / root).rglob("*.h")):
            rel = str(h.relative_to(ksrc / "include"))
            if rel not in existing:
                variants.append((f"+{rel}", src.replace(anchor, f"#include <{rel}>\n{anchor}", 1)))
    for line in re.findall(r"^#include .*$", src, re.M):
        variants.append((f"-{line}", src.replace(line + "\n", "", 1)))
    print(f"variants: {len(variants)}")

    tmpdir = ksrc / "drivers/base/power"

    def test(v):
        name, text = v
        with tempfile.NamedTemporaryFile("w", suffix=".c", dir=tmpdir, delete=False) as f:
            f.write(text)
            path = f.name
        try:
            res = run(cpp, gks, path, out)
        finally:
            os.unlink(path)
        if not res:
            return name, -1
        return name, sum(res.get(s) == c for s, c in target.items())

    with ThreadPoolExecutor(args.jobs) as ex:
        results = list(ex.map(test, variants))

    full = [n for n, k in results if k == len(target)]
    best = sorted((r for r in results if r[1] > 0), key=lambda r: -r[1])[:15]
    failed = sum(1 for _, k in results if k < 0)
    print(f"variants that did not preprocess: {failed}")
    print("best partial matches:", best)
    if full:
        print("FULL MATCH:", full)
        return 0
    print("NO single-change variant reproduces all stock CRCs")
    return 1


if __name__ == "__main__":
    sys.exit(main())
