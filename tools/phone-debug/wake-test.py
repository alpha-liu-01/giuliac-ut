#!/usr/bin/env python3
"""Stage 3, item 3 (the black screen after a wake): press a virtual power key N times off and on
(/dev/uinput, as root) and check after each wake that the panel retires new frames."""
import fcntl, os, struct, sys, time
N = int(sys.argv[1]) if len(sys.argv) > 1 else 30
EV_SYN, EV_KEY, KEY_POWER = 0, 1, 116
UI_SET_EVBIT, UI_SET_KEYBIT, UI_DEV_SETUP, UI_DEV_CREATE, UI_DEV_DESTROY = 0x40045564, 0x40045565, 0x405c5503, 0x5501, 0x5502
DPMS, RETIRE = "/sys/class/drm/card0-DSI-1/dpms", "/sys/class/drm/sde-crtc-0/retire_frame_event"
def rd(p): return open(p).read().strip()
def retire(): return int(rd(RETIRE).split("=", 1)[1])
fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY); fcntl.ioctl(fd, UI_SET_KEYBIT, KEY_POWER)
fcntl.ioctl(fd, UI_DEV_SETUP, struct.pack("HHHH80sI", 0x06, 0x1, 0x1, 1, b"giuliac-test-power-key", 0))
fcntl.ioctl(fd, UI_DEV_CREATE); time.sleep(2)
def ev(t, c, v): os.write(fd, struct.pack("llHHi", 0, 0, t, c, v))
def press():
    ev(EV_KEY, KEY_POWER, 1); ev(EV_SYN, 0, 0); time.sleep(0.1); ev(EV_KEY, KEY_POWER, 0); ev(EV_SYN, 0, 0)
ok = 0
try:
    if rd(DPMS) != "On":
        press(); time.sleep(3)
    for i in range(1, N + 1):
        press(); time.sleep(2.5)
        off = rd(DPMS)
        before = retire()
        press(); time.sleep(3)
        on, after = rd(DPMS), retire()
        if off == "Off" and on == "On" and after > before:
            ok += 1
        else:
            print("cycle %d: off=%s on=%s frames after the wake: %s" % (i, off, on, after > before), flush=True)
            if on == "On" and after <= before:
                time.sleep(5)
                print("  5 s later: frames %s" % (retire() > before), flush=True)
                break
finally:
    fcntl.ioctl(fd, UI_DEV_DESTROY); os.close(fd)
print("%d of %d wakes fine" % (ok, N))
