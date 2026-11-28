#!/usr/bin/env python3
# Item 17: the panel's exact refresh period over N seconds, from the vsync timestamps
import os, select, sys, time
secs = float(sys.argv[1]); fd = os.open("/sys/class/drm/sde-crtc-0/vsync_event", os.O_RDONLY)
p = select.poll(); p.register(fd, select.POLLPRI | select.POLLERR); os.read(fd, 128)
ts = []; t0 = time.monotonic()
while time.monotonic() - t0 < secs:
    if p.poll(200):
        os.lseek(fd, 0, 0)
        for l in os.read(fd, 128).decode().splitlines():
            if l.startswith("VSYNC="):
                v = int(l[6:])
                if not ts or v > ts[-1]: ts.append(v)
iv = [b - a for a, b in zip(ts, ts[1:])]
med = sorted(iv)[len(iv) // 2]
# whole periods between first and last timestamp, each interval rounded to the median
n = sum(round(x / med) for x in iv)
per = (ts[-1] - ts[0]) / n
print("%d events, median %.4f ms, period %.4f ms = %.4f Hz" % (len(ts), med / 1e6, per / 1e6, 1e9 / per))
