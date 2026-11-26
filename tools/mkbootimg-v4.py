#!/usr/bin/env python3
"""Write an Android boot image, header v4, as giuliac's bootloader expects
(the layout of AOSP include/bootimg/bootimg.h, boot_img_hdr_v4; page size 4096):
  boot:      the kernel only (the ramdisk lives in init_boot)
  init_boot: a ramdisk only
No AVB footer: the phone's vbmeta has verification off (flags 3; stage 0, item 3).

Usage:
  mkbootimg-v4.py --kernel Image [--ramdisk RD] [--os-version 16.0.0] [--patch-level 2026-09]
                  [--cmdline ''] -o OUT
"""
import argparse
import struct

PAGE = 4096
HEADER_SIZE = 1584  # boot_img_hdr_v4: v3's 1580 bytes plus signature_size


def os_field(version, patch):
    a, b, c = (int(x) for x in version.split("."))
    y, m = (int(x) for x in patch.split("-"))
    return (((a << 14) | (b << 7) | c) << 11) | (((y - 2000) << 4) | m)


def pad(data):
    return data + b"\0" * (-len(data) % PAGE)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kernel")
    ap.add_argument("--ramdisk")
    ap.add_argument("--os-version", default="16.0.0")
    ap.add_argument("--patch-level", default="2026-09")
    ap.add_argument("--cmdline", default="")
    ap.add_argument("-o", "--output", required=True)
    a = ap.parse_args()
    kernel = open(a.kernel, "rb").read() if a.kernel else b""
    ramdisk = open(a.ramdisk, "rb").read() if a.ramdisk else b""
    cmdline = a.cmdline.encode()
    if len(cmdline) >= 1536:
        raise SystemExit("cmdline too long")
    hdr = struct.pack("<8s4I4I", b"ANDROID!", len(kernel), len(ramdisk),
                      os_field(a.os_version, a.patch_level), HEADER_SIZE, 0, 0, 0, 0)
    hdr += struct.pack("<I", 4)  # header_version
    hdr += cmdline.ljust(1536, b"\0")
    hdr += struct.pack("<I", 0)  # signature_size
    assert len(hdr) == HEADER_SIZE
    with open(a.output, "wb") as f:
        f.write(pad(hdr) + pad(kernel) + pad(ramdisk))


if __name__ == "__main__":
    main()
