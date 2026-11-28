#!/usr/bin/env python3
# Item 17: the sequence of retire intervals (ms, one per line, with the retire time in s)
import os, select, sys, time
secs = float(sys.argv[1]); path = "/sys/class/drm/sde-crtc-0/retire_frame_event"
fd = os.open(path, os.O_RDONLY); p = select.poll(); p.register(fd, select.POLLPRI | select.POLLERR)
os.read(fd, 128); last = None; t0 = time.monotonic(); first = None
while time.monotonic() - t0 < secs:
    if p.poll(200):
        os.lseek(fd, 0, 0)
        for l in os.read(fd, 128).decode().splitlines():
            if "=" in l:
                try: ts = int(l.split("=", 1)[1])
                except ValueError: continue
                first = first or ts
                if last and ts > last: print("%.3f %.2f" % ((ts - first) / 1e9, (ts - last) / 1e6))
                last = ts
                break
