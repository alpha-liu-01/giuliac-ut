#!/usr/bin/env python3
"""core-backtrace.py CORE [THREADS] -- where an aarch64 core dump's threads were, as library offsets.

Reads the core on the phone and prints, per thread (the one that took the signal first), the pc,
the lr and the frame-pointer chain (Ubuntu 24.04 builds with frame pointers) as "path+0xFILEOFFSET",
plus the signal and the faulting address's mapping. Prints code addresses only, never memory
contents (a Lomiri core holds typed text), so the core can stay on the phone; the offsets are
turned into function names on the PC from copies of the same libraries (llvm-symbolizer).
On the phone: python3 -I core-backtrace.py /home/phablet/core 3
"""
import struct
import sys

path = sys.argv[1]
want_threads = int(sys.argv[2]) if len(sys.argv) > 2 else 1
f = open(path, 'rb')
ehdr = f.read(64)
assert ehdr[:4] == b'\x7fELF' and ehdr[4] == 2, 'not an ELF64 core'
e_phoff, = struct.unpack_from('<Q', ehdr, 32)
e_phentsize, e_phnum = struct.unpack_from('<HH', ehdr, 54)

loads, notes = [], []
f.seek(e_phoff)
for _ in range(e_phnum):
    p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = \
        struct.unpack('<IIQQQQQQ', f.read(e_phentsize)[:56])
    if p_type == 1:
        loads.append((p_vaddr, p_vaddr + p_filesz, p_offset))
    elif p_type == 4:
        notes.append((p_offset, p_filesz))


def read_mem(addr, n):
    for b, e, off in loads:
        if b <= addr and addr + n <= e:
            f.seek(off + addr - b)
            return f.read(n)
    return None


threads, files, siginfo = [], [], None
for off, size in notes:
    f.seek(off)
    data = f.read(size)
    pos = 0
    while pos + 12 <= len(data):
        namesz, descsz, ntype = struct.unpack_from('<III', data, pos)
        pos += 12
        pos += (namesz + 3) & ~3
        desc = data[pos:pos + descsz]
        pos += (descsz + 3) & ~3
        if ntype == 1:  # NT_PRSTATUS: pr_reg at offset 112, x0..x30, sp, pc, pstate
            regs = struct.unpack_from('<34Q', desc, 112)
            pid, = struct.unpack_from('<I', desc, 32)
            threads.append((pid, regs))
        elif ntype == 0x53494749:  # NT_SIGINFO
            signo, errno_, code = struct.unpack_from('<iii', desc, 0)
            addr, = struct.unpack_from('<Q', desc, 16)
            siginfo = (signo, code, addr)
        elif ntype == 0x46494c45:  # NT_FILE
            count, page = struct.unpack_from('<QQ', desc, 0)
            ents = [struct.unpack_from('<QQQ', desc, 16 + 24 * i) for i in range(count)]
            names = desc[16 + 24 * count:].split(b'\0')
            for (s, e, pgoff), name in zip(ents, names):
                files.append((s, e, pgoff * page, name.decode(errors='replace')))


def where(addr):
    addr &= 0x0000ffffffffffff  # drop pointer authentication bits
    for s, e, off, name in files:
        if s <= addr < e:
            return '%s+0x%x' % (name, addr - s + off)
    return 'unmapped/anonymous 0x%x' % addr if addr else '0'


if siginfo:
    print('signal %d code %d, fault address in: %s' % (siginfo[0], siginfo[1], where(siginfo[2])))
print('%d threads' % len(threads))
for pid, regs in threads[:want_threads]:
    x29, x30, sp, pc = regs[29], regs[30], regs[31], regs[32]
    print('thread %d' % pid)
    print('  pc %s' % where(pc))
    print('  lr %s' % where(x30))
    fp, depth = x29, 0
    while fp and depth < 40:
        rec = read_mem(fp, 16)
        if rec is None:
            break
        nfp, ret = struct.unpack('<QQ', rec)
        if ret:
            print('  #%-2d %s' % (depth, where(ret)))
        if nfp <= fp:
            break
        fp, depth = nfp, depth + 1
