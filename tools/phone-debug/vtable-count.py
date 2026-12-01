#!/usr/bin/env python3
"""vtable-count.py PID LIB VADDR... -- how many live C++ objects of a class a process holds (read-only).

Counts the 8-byte words in the process's anonymous read-write memory (heap, malloc arenas) that
equal LIB's load address plus VADDR (a vtable address point, found on the PC from the library's
relocations). An object with virtual functions starts with such a pointer, so the count follows
the number of live objects. Prints counts only, never memory contents.
On the phone: python3 -I vtable-count.py 1234 graphics-android2.so.16 0x7cb18 0x7cff0
"""
import struct
import sys

pid, lib = int(sys.argv[1]), sys.argv[2]
vaddrs = [int(v, 16) for v in sys.argv[3:]]
maps = [l.split() for l in open('/proc/%d/maps' % pid)]
bias = None
for f in maps:
    if len(f) >= 6 and f[5].endswith('/' + lib) and int(f[2], 16) == 0:
        bias = int(f[0].split('-')[0], 16)
        break
if bias is None:
    sys.exit('%s is not mapped in %d' % (lib, pid))
patterns = [struct.pack('<Q', bias + v) for v in vaddrs]
counts = [0] * len(patterns)
with open('/proc/%d/mem' % pid, 'rb') as mem:
    for f in maps:
        if f[1] != 'rw-p' or (len(f) >= 6 and (f[5].startswith('/') or f[5] in ('[stack]', '[vvar]'))):
            continue
        b, e = (int(x, 16) for x in f[0].split('-'))
        pos = b
        while pos < e:
            n = min(1 << 22, e - pos)
            try:
                mem.seek(pos)
                data = mem.read(n)
            except OSError:
                pos += n
                continue
            for i, p in enumerate(patterns):
                counts[i] += data.count(p)
            pos += n
print(' '.join('0x%x:%d' % (v, c) for v, c in zip(vaddrs, counts)))
