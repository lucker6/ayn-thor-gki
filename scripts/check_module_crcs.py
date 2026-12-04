#!/usr/bin/env python3
"""Device CRC gate for the AYN Thor GKI kernel.

Checks that every symbol imported by the stock vendor/system modules
(device/baseline/module_crcs.txt) is either
  * exported by the kernel under test (vmlinux.symvers) with an identical CRC, or
  * exported by another stock module (device/baseline/module_exports.txt).

Any CRC mismatch or unresolved symbol means a stock module would fail to load.
Options:
  --ignore FILE           symbols to skip (e.g. only used by modules never loaded)
  --expect-failures FILE  pass only if the failing symbols are EXACTLY this set
                          (used to validate a vanilla build against known deviations)

Exit code: 0 = pass, 1 = fail, 2 = bad input (missing/empty reference).
"""

import argparse
import sys
from collections import defaultdict
from pathlib import Path


def load_reference(path: Path) -> dict[str, tuple[int, set[str]]]:
    ref: dict[str, tuple[int, set[str]]] = {}
    for line in path.read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        sym, crc, module, source = line.split("\t")
        value = int(crc, 16)
        if sym in ref and ref[sym][0] != value:
            raise SystemExit(f"reference inconsistent: {sym} has two CRCs")
        ref.setdefault(sym, (value, set()))[1].add(f"{source}/{module}")
    return ref


def load_symvers(path: Path) -> dict[str, int]:
    syms: dict[str, int] = {}
    for line in path.read_text().splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            syms[parts[1]] = int(parts[0], 16)
    return syms


def read_list(path: Path) -> set[str]:
    return {l.split("#")[0].strip() for l in path.read_text().splitlines()} - {""}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--symvers", required=True, type=Path, help="vmlinux.symvers of the kernel under test")
    ap.add_argument("--reference", type=Path, default=Path("device/baseline/module_crcs.txt"))
    ap.add_argument("--module-exports", type=Path, default=Path("device/baseline/module_exports.txt"))
    ap.add_argument("--ignore", type=Path, help="file with symbols to skip (one per line, # comments)")
    ap.add_argument("--expect-failures", type=Path, help="pass only if failing symbols equal this set")
    ap.add_argument("--show", type=int, default=40, help="max entries to list per category")
    args = ap.parse_args()

    for p in (args.symvers, args.reference, args.module_exports):
        if not p.is_file() or p.stat().st_size == 0:
            print(f"ERROR: missing or empty input: {p}", file=sys.stderr)
            return 2

    ref = load_reference(args.reference)
    kernel = load_symvers(args.symvers)
    mod_exports = {line.split("\t")[0] for line in args.module_exports.read_text().splitlines() if line}
    if len(ref) < 1000 or len(kernel) < 1000:
        print(f"ERROR: implausibly small input (reference={len(ref)}, symvers={len(kernel)})", file=sys.stderr)
        return 2

    ignored = read_list(args.ignore) if args.ignore else set()
    matched, mismatched, unresolved, from_modules = [], [], [], 0
    for sym, (crc, users) in sorted(ref.items()):
        if sym in ignored:
            continue
        if sym in kernel:
            (matched if kernel[sym] == crc else mismatched).append((sym, crc, kernel.get(sym), users))
        elif sym in mod_exports:
            from_modules += 1
        else:
            unresolved.append((sym, crc, None, users))

    affected = defaultdict(int)
    for _, _, _, users in mismatched + unresolved:
        for u in users:
            affected[u] += 1

    print("=" * 66)
    print(" AYN Thor device CRC gate")
    print(f" kernel symvers      : {args.symvers} ({len(kernel)} exports)")
    print(f" imported symbols    : {len(ref)}")
    print(f"  matched in vmlinux : {len(matched)}")
    print(f"  provided by modules: {from_modules}")
    print(f"  CRC MISMATCH       : {len(mismatched)}")
    print(f"  UNRESOLVED         : {len(unresolved)}")
    print(f" affected modules    : {len(affected)}")
    print("=" * 66)
    for title, rows in (("CRC mismatches", mismatched), ("Unresolved symbols", unresolved)):
        if rows:
            print(f"{title} (first {args.show}):")
            for sym, crc, got, users in rows[: args.show]:
                got_s = f"0x{got:08x}" if got is not None else "-"
                print(f"  {sym}: stock 0x{crc:08x}, kernel {got_s}, used by {', '.join(sorted(users)[:3])}")
    if affected:
        print(f"Most affected modules (first {args.show}):")
        for mod, n in sorted(affected.items(), key=lambda x: -x[1])[: args.show]:
            print(f"  {mod}: {n}")
    failing = {r[0] for r in mismatched + unresolved}
    if args.expect_failures:
        expected = read_list(args.expect_failures)
        print(f" ignored symbols     : {len(ignored)}")
        print(f" expected failures   : {len(expected)}")
        missing, extra = sorted(expected - failing), sorted(failing - expected)
        for title, rows in (("Expected to fail but passed", missing), ("Unexpected failures", extra)):
            if rows:
                print(f"{title}: {', '.join(rows[: args.show])}")
        ok = not missing and not extra
        print("RESULT: PASS (failures match expectation)" if ok else "RESULT: FAIL (failures differ from expectation)")
        return 0 if ok else 1
    ok = not failing
    print("RESULT: PASS" if ok else "RESULT: FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
