#!/usr/bin/env python3
# Item 17: raw retire and vsync timestamps (ns), "R ts" / "V ts", for N seconds
import os, select, sys, time
secs = float(sys.argv[1]); base = "/sys/class/drm/sde-crtc-0/"
fds = {os.open(base + "retire_frame_event", os.O_RDONLY): "R", os.open(base + "vsync_event", os.O_RDONLY): "V"}
p = select.poll(); last = {}
for fd in fds: p.register(fd, select.POLLPRI | select.POLLERR); os.read(fd, 128)
t0 = time.monotonic(); out = []
while time.monotonic() - t0 < secs:
    for fd, _ in p.poll(200):
        os.lseek(fd, 0, 0)
        l = os.read(fd, 128).decode().splitlines()[0]
        try: v = int(l.split("=", 1)[1])
        except (IndexError, ValueError): continue
        if last.get(fd) != v: out.append("%s %d" % (fds[fd], v)); last[fd] = v
print("\n".join(out))
