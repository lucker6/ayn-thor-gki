#!/usr/bin/env python3
"""Disable device tree nodes in one DTB of a vendor_boot v4 image.

Usage:
  patch_vendor_boot_dtb.py IN.img OUT.img DTB_INDEX NODE_PATH [NODE_PATH ...]

Sets status = "disabled" on every NODE_PATH in DTB number DTB_INDEX (0-based,
the value of androidboot.dtb_idx) with fdtput, then splices the new DTB block
into the image. Only the DTB block and the dtb_size header field change; the
DTB block must still fit into its page-aligned slot so that every following
section keeps its offset. Requires fdtput/fdtget (device-tree-compiler).
"""
import hashlib
import os
import struct
import subprocess
import sys
import tempfile

MAGIC = b"VNDRBOOT"
FDT_MAGIC = b"\xd0\x0d\xfe\xed"
# vendor_boot v4 header: magic[8], header_version, page_size, kernel_addr,
# ramdisk_addr, vendor_ramdisk_size, cmdline[2048], tags_addr, name[16],
# header_size, dtb_size, dtb_addr(u64), ...
OFF_VERSION = 8
OFF_PAGE = 12
OFF_VRSIZE = 24
OFF_HSIZE = 28 + 2048 + 4 + 16
OFF_DTBSIZE = OFF_HSIZE + 4


def align(x, page):
    return (x + page - 1) // page * page


def split_dtbs(block):
    blobs, pos = [], 0
    while pos < len(block):
        if block[pos:pos + 4] != FDT_MAGIC:
            raise SystemExit(f"no FDT magic at DTB block offset {pos}")
        size = struct.unpack_from(">I", block, pos + 4)[0]
        blobs.append(block[pos:pos + size])
        pos += size
    return blobs


def main():
    if len(sys.argv) < 5:
        raise SystemExit(__doc__)
    src, dst, index, nodes = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4:]
    img = bytearray(open(src, "rb").read())
    if img[:8] != MAGIC:
        raise SystemExit("not a vendor_boot image")
    version, page = struct.unpack_from("<II", img, OFF_VERSION)
    if version != 4:
        raise SystemExit(f"header version {version}, expected 4")
    vrsize = struct.unpack_from("<I", img, OFF_VRSIZE)[0]
    hsize, dtbsize = struct.unpack_from("<II", img, OFF_HSIZE)
    dtb_off = align(hsize, page) + align(vrsize, page)
    slot = align(dtbsize, page)
    blobs = split_dtbs(bytes(img[dtb_off:dtb_off + dtbsize]))
    print(f"page {page}, DTB block at {dtb_off}, {dtbsize} bytes, slot {slot}, {len(blobs)} DTBs")

    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "dtb")
        open(path, "wb").write(blobs[index])
        for node in nodes:
            # fails if the node does not exist
            subprocess.run(["fdtget", "-l", path, node], check=True, capture_output=True)
            subprocess.run(["fdtput", "-t", "s", path, node, "status", "disabled"], check=True)
            got = subprocess.run(["fdtget", path, node, "status"], check=True,
                                 capture_output=True, text=True).stdout.strip()
            if got != "disabled":
                raise SystemExit(f"{node}: status is {got!r}")
            print(f"disabled {node}")
        new = open(path, "rb").read()

    blobs[index] = new
    block = b"".join(blobs)
    if len(block) > slot:
        raise SystemExit(f"new DTB block {len(block)} bytes does not fit slot {slot}")
    img[dtb_off:dtb_off + slot] = block + b"\0" * (slot - len(block))
    struct.pack_into("<I", img, OFF_DTBSIZE, len(block))
    open(dst, "wb").write(img)
    print(f"DTB {index}: {len(blobs[index]) - 0} bytes, block {dtbsize} -> {len(block)}")
    print(f"sha256 {hashlib.sha256(img).hexdigest()}  {dst}")


if __name__ == "__main__":
    main()
