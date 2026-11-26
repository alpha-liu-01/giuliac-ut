#!/usr/bin/env python3
"""Print the header of Android boot images (v3/v4), vendor_boot images (v3/v4) and recovery
images, and optionally extract their parts. Reads files only.

Usage: bootimg-info.py IMAGE [OUTDIR]
Layouts: AOSP include/bootimg/bootimg.h (boot_img_hdr_v3/v4, vendor_boot_img_hdr_v3/v4).
"""
import os
import struct
import sys


def pages(size, page):
    return (size + page - 1) // page


def os_version(v):
    if v == 0:
        return "unset"
    ver, lvl = v >> 11, v & 0x7FF
    a, b, c = ver >> 14, (ver >> 7) & 0x7F, ver & 0x7F
    return f"Android {a}.{b}.{c}, patch level {(lvl >> 4) + 2000}-{lvl & 0xF:02d}"


def cstr(b):
    return b.split(b"\0", 1)[0].decode(errors="replace")


def save(out, name, data):
    if out and data:
        with open(os.path.join(out, name), "wb") as f:
            f.write(data)


def boot(img, out):
    kernel_size, ramdisk_size, osv, header_size = struct.unpack_from("<4I", img, 8)
    header_version = struct.unpack_from("<I", img, 40)[0]
    if header_version < 3:
        print(f"header v{header_version}: only v3/v4 handled")
        return
    cmdline = cstr(img[44:44 + 1536])
    sig = struct.unpack_from("<I", img, 1580)[0] if header_version >= 4 else 0
    page = 4096
    print(f"type boot, header v{header_version}, page {page}")
    print(f"kernel {kernel_size} bytes, ramdisk {ramdisk_size} bytes, signature {sig} bytes")
    print(f"os version: {os_version(osv)}")
    print(f"cmdline: {cmdline!r}")
    k_off = page
    r_off = k_off + pages(kernel_size, page) * page
    s_off = r_off + pages(ramdisk_size, page) * page
    kernel = img[k_off:k_off + kernel_size]
    if kernel:
        # The kernel version string, as `strings | grep "Linux version"` would find it
        i = kernel.find(b"Linux version ")
        if i >= 0:
            print("kernel string:", cstr(kernel[i:i + 300]).split("\n")[0])
        else:
            print("kernel string: not found (compressed kernel?) magic", kernel[:4].hex())
    ramdisk = img[r_off:r_off + ramdisk_size]
    if ramdisk:
        print("ramdisk magic:", ramdisk[:4].hex())
    save(out, "kernel", kernel)
    save(out, "ramdisk", ramdisk)
    save(out, "signature", img[s_off:s_off + sig])


def vendor_boot(img, out):
    (header_version, page, _kaddr, _raddr, ramdisk_size) = struct.unpack_from("<5I", img, 8)
    cmdline = cstr(img[28:28 + 2048])
    off = 28 + 2048
    _tags, = struct.unpack_from("<I", img, off)
    name = cstr(img[off + 4:off + 20])
    header_size, dtb_size = struct.unpack_from("<2I", img, off + 20)
    print(f"type vendor_boot, header v{header_version}, page {page}, header {header_size} bytes")
    print(f"board name: {name!r}")
    print(f"vendor ramdisks {ramdisk_size} bytes, dtb {dtb_size} bytes")
    print(f"cmdline: {cmdline!r}")
    table_size = entries = entry_size = bootconfig = 0
    if header_version >= 4:
        table_size, entries, entry_size, bootconfig = struct.unpack_from("<4I", img, off + 36)
        print(f"ramdisk table: {entries} entries, bootconfig {bootconfig} bytes")
    r_off = pages(header_size, page) * page
    d_off = r_off + pages(ramdisk_size, page) * page
    t_off = d_off + pages(dtb_size, page) * page
    b_off = t_off + pages(table_size, page) * page
    types = {0: "none", 1: "platform", 2: "recovery", 3: "dlkm"}
    ramdisks = img[r_off:r_off + ramdisk_size]
    for i in range(entries):
        e = t_off + i * entry_size
        size, offset, rtype = struct.unpack_from("<3I", img, e)
        rname = cstr(img[e + 12:e + 12 + 32])
        print(f"  ramdisk {i}: {rname!r} type {types.get(rtype, rtype)}, {size} bytes")
        save(out, f"vendor_ramdisk_{i}_{rname or 'unnamed'}", ramdisks[offset:offset + size])
    if not entries:
        save(out, "vendor_ramdisk", ramdisks)
    save(out, "dtb", img[d_off:d_off + dtb_size])
    if bootconfig:
        bc = img[b_off:b_off + bootconfig]
        print("bootconfig:", bc.decode(errors="replace").strip().replace("\n", " | "))
        save(out, "bootconfig", bc)


def main():
    path = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else None
    if out:
        os.makedirs(out, exist_ok=True)
    with open(path, "rb") as f:
        img = f.read()
    magic = img[:8]
    print(f"== {os.path.basename(path)}")
    if magic == b"ANDROID!":
        boot(img, out)
    elif magic == b"VNDRBOOT":
        vendor_boot(img, out)
    else:
        print("unknown magic", magic.hex())


if __name__ == "__main__":
    main()
