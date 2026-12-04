#!/usr/bin/env python3
"""Config gate: every difference between the final .config and plain gki_defconfig
must be on the allowlist, and every fragment setting must have taken effect."""

import argparse
import re
import sys
from pathlib import Path


def load(path: Path) -> dict[str, str]:
    cfg = {}
    for line in path.read_text().splitlines():
        if m := re.match(r"^(CONFIG_\w+)=(.*)$", line):
            cfg[m.group(1)] = m.group(2)
        elif m := re.match(r"^# (CONFIG_\w+) is not set$", line):
            cfg[m.group(1)] = "n"
    return cfg


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--base", required=True, type=Path, help=".config from plain gki_defconfig")
    ap.add_argument("--final", required=True, type=Path)
    ap.add_argument("--fragment", required=True, type=Path, action="append")
    ap.add_argument("--allowlist", required=True, type=Path)
    a = ap.parse_args()

    base, final = load(a.base), load(a.final)
    frag = {}
    for f in a.fragment:
        frag.update(load(f))
    allowed = {l.split()[0] for l in a.allowlist.read_text().splitlines() if l.strip() and not l.startswith("#")}
    ok = True
    for k, v in sorted(frag.items()):
        got = final.get(k, "n")
        if got != v:
            print(f"FAIL fragment not applied: {k}={v}, final has {got}")
            ok = False
    diffs = sorted(k for k in set(base) | set(final) if base.get(k, "n") != final.get(k, "n"))
    for k in diffs:
        flag = "ok  " if k in allowed else "FAIL"
        ok &= k in allowed
        print(f"{flag} {k}: {base.get(k, 'n')} -> {final.get(k, 'n')}")
    print(f"{len(diffs)} differences from gki_defconfig")
    print("RESULT: PASS" if ok else "RESULT: FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
