#!/usr/bin/env python3
"""Check whether kernel modules only use the GKI kernel module interface (KMI).

For every module, each symbol it imports (its __versions section: checksum + name) is either
  - in the GKI symbol list (an abi_gki_aarch64.stg file) with the same checksum: "kmi ok",
  - in the GKI list with another checksum: "kmi crc mismatch",
  - exported by another of the given modules: "from a module",
  - none of these: "outside the kmi" (the module needs a symbol only this kernel exports).
A module loads on a different GKI kernel of the same branch only if it has none of the
last two kinds... and if that kernel keeps the GKI checksums.

Usage: kmi-check.py ABI.stg|Module.symvers MODULE_DIR [MODULE_DIR ...]
(With a Module.symvers, "kmi" means the symbols that kernel build exports.)
Reads files only.
"""
import os
import re
import struct
import sys
from collections import defaultdict


def symvers_symbols(path):
    """A kernel build's Module.symvers: CRC, symbol, module, export type, namespace."""
    syms = {}
    with open(path) as f:
        for line in f:
            crc, name = line.split("\t")[:2]
            syms[name] = int(crc, 16)
    return syms


def stg_symbols(path):
    if os.path.basename(path) == "Module.symvers":
        return symvers_symbols(path)
    syms = {}
    name = crc = None
    with open(path) as f:
        inside = False
        for line in f:
            if line.startswith("elf_symbol {"):
                inside, name, crc = True, None, None
            elif inside and line.startswith("}"):
                if name and crc is not None:
                    syms[name] = crc
                inside = False
            elif inside:
                m = re.match(r"\s+name: \"(.*)\"", line)
                if m:
                    name = m.group(1)
                m = re.match(r"\s+crc: (0x[0-9a-f]+)", line)
                if m:
                    crc = int(m.group(1), 16)
    return syms


def sections(data):
    """Map section name -> bytes for a little-endian ELF64 file."""
    shoff, = struct.unpack_from("<Q", data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from("<3H", data, 0x3A)
    hdrs = []
    for i in range(shnum):
        off = shoff + i * shentsize
        name, _type, _flags, _addr, offset, size = struct.unpack_from("<IIQQQQ", data, off)
        hdrs.append((name, offset, size))
    stroff, strsize = hdrs[shstrndx][1], hdrs[shstrndx][2]
    strtab = data[stroff:stroff + strsize]
    out = {}
    for name, offset, size in hdrs:
        n = strtab[name:strtab.index(b"\0", name)].decode()
        out[n] = data[offset:offset + size]
    return out


def imports(sec):
    v = sec.get("__versions", b"")
    for i in range(0, len(v), 64):
        crc, = struct.unpack_from("<Q", v, i)
        name = v[i + 8:i + 64].split(b"\0", 1)[0].decode()
        yield name, crc & 0xFFFFFFFF


def exports(sec):
    s = sec.get("__ksymtab_strings", b"")
    return {x.decode() for x in s.split(b"\0") if x}


def main():
    gki = stg_symbols(sys.argv[1])
    mods = {}
    for d in sys.argv[2:]:
        for root, _dirs, files in os.walk(d):
            for f in files:
                if f.endswith(".ko"):
                    p = os.path.join(root, f)
                    with open(p, "rb") as fh:
                        mods[p] = sections(fh.read())
    exported = set()
    for sec in mods.values():
        exported |= exports(sec)
    print(f"GKI symbols with checksums: {len(gki)}")
    print(f"modules: {len(mods)}, symbols they export: {len(exported)}")
    totals = defaultdict(int)
    bad = defaultdict(list)
    for p, sec in sorted(mods.items()):
        for name, crc in imports(sec):
            if name == "module_layout":
                kind = "kmi ok" if gki.get(name, crc) == crc else "kmi crc mismatch"
            elif name in gki:
                kind = "kmi ok" if gki[name] == crc else "kmi crc mismatch"
            elif name in exported:
                kind = "from a module"
            else:
                kind = "outside the kmi"
            totals[kind] += 1
            if kind in ("kmi crc mismatch", "outside the kmi"):
                bad[kind].append((os.path.relpath(p), name, crc))
    for k in ("kmi ok", "from a module", "kmi crc mismatch", "outside the kmi"):
        print(f"{k}: {totals[k]} imports")
    for k, rows in bad.items():
        print(f"\n== {k}: {len(rows)} imports in {len({r[0] for r in rows})} modules")
        by_sym = defaultdict(list)
        for p, name, crc in rows:
            by_sym[name].append(os.path.basename(p))
        for name, ms in sorted(by_sym.items(), key=lambda x: -len(x[1])):
            print(f"  {name}: {len(ms)} modules, e.g. {', '.join(sorted(ms)[:4])}")


if __name__ == "__main__":
    main()
