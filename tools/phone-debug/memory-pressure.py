#!/usr/bin/env python3
"""Memory pressure in steps, to see when the GPU driver pushes out a background process's GPU memory
(UTDeck's port item P19; docs/stage3-display-performance.md, item 12, 2026-12-07).

KGSL reclaims a process in "background" (/sys/class/kgsl/kgsl/proc/PID/state) only from kswapd's
shrinker pass, so only when memory is short. This takes memory in steps of STEP MB, filled with data
zram cannot compress (a random 1 MB block repeated, so each 4 KB page is random), until MemAvailable
falls to FLOOR MB (or free swap to 1.5 GB), holds it HOLD seconds, then frees it all. At each step
and every 2 s it prints the memory, kswapd's work (/proc/vmstat) and, for every process whose GPU
state is not "foreground", how much of its GPU memory the driver has pushed out. Run as phablet:

  ssh ... 'python3 -I - 800 256 20' < tools/phone-debug/memory-pressure.py   # FLOOR STEP HOLD

Nothing on storage changes. Other programs' memory may go to zram meanwhile (the phone may stutter);
the floor stops it well before the kernel would have to end a process.
"""
import os
import sys
import time

floor_mb = int(sys.argv[1]) if len(sys.argv) > 1 else 800
step_mb = int(sys.argv[2]) if len(sys.argv) > 2 else 256
hold_s = float(sys.argv[3]) if len(sys.argv) > 3 else 20.0
SWAP_FLOOR_MB = 1536
KGSL = "/sys/class/kgsl/kgsl/proc/"
VMSTAT = ("pgscan_kswapd", "pgsteal_kswapd", "slabs_scanned", "pswpout", "allocstall_normal",
          "allocstall_movable")


def meminfo():
    out = {}
    with open("/proc/meminfo") as f:
        for line in f:
            k, v = line.split(":")
            out[k] = int(v.split()[0]) // 1024
    return out


def vmstat():
    out = {}
    with open("/proc/vmstat") as f:
        for line in f:
            k, v = line.split()
            if k in VMSTAT:
                out[k] = int(v)
    return out


def background():
    out = []
    for p in sorted(os.listdir(KGSL), key=int):
        try:
            with open(KGSL + p + "/state") as f:
                if f.read().strip() == "foreground":
                    continue
            with open(KGSL + p + "/gpumem_reclaimed") as f:
                out.append("%s:%.1f" % (p, int(f.read()) / 1048576))
        except OSError:
            pass
    return " ".join(out) or "none"


t0 = time.monotonic()
v0 = vmstat()


def report(note):
    m, v = meminfo(), vmstat()
    print("%6.1f s %-8s avail=%5d free=%5d cache=%5d swapfree=%5d | %s | background GPU MB pushed out: %s"
          % (time.monotonic() - t0, note, m["MemAvailable"], m["MemFree"], m["Cached"], m["SwapFree"],
             " ".join("%s+%d" % (k, v[k] - v0.get(k, 0)) for k in VMSTAT if k in v), background()),
          flush=True)
    return m


block = bytearray(os.urandom(1 << 20))
held = []
m = report("start")
try:
    while m["MemAvailable"] - step_mb > floor_mb and m["SwapFree"] > SWAP_FLOOR_MB:
        held.append(block * step_mb)
        m = report("+%d MB" % (len(held) * step_mb))
        time.sleep(0.5)
    end = time.monotonic() + hold_s
    while time.monotonic() < end:
        time.sleep(2)
        report("holding")
finally:
    held.clear()
    for _ in range(5):
        time.sleep(2)
        report("freed")
