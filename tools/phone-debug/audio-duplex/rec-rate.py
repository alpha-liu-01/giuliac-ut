#!/usr/bin/env python3
"""UTDeck's port item P10 (docs/stage4-hardware.md, item 17): does the microphone deliver all of its
samples? Records RATE Hz mono through PulseAudio (parec, 10 ms fragments) and counts the samples a
second from the first sound on, for SECONDS (default 7). Packaged and fixed alike: about 100.3 %; the
first fix of item 17 gave 85 to 87 %. On the phone, as phablet:

    python3 rec-rate.py RATE [SECONDS]
"""
import os
import subprocess
import sys
import time

rate = int(sys.argv[1])
seconds = float(sys.argv[2]) if len(sys.argv) > 2 else 7
os.environ.setdefault("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid())
p = subprocess.Popen(["parec", "--rate=%d" % rate, "--channels=1", "--format=s16le", "--latency-msec=10"],
                     stdout=subprocess.PIPE)
n, n0, first, t0 = 0, 0, None, time.time()
while time.time() - t0 < seconds + 3:
    d = p.stdout.read1(65536)
    if d and first is None and any(d):
        first, n0 = time.time(), n
    n += len(d) // 2
    if first and time.time() - first > seconds:
        break
p.kill()
if first is None:
    sys.exit("no sound from the microphone")
el = time.time() - first
print("%5d Hz asked: first sound after %.2f s; then %.0f samples a second (%.1f %%)" % (
    rate, first - t0, (n - n0) / el, 100 * (n - n0) / el / rate))
