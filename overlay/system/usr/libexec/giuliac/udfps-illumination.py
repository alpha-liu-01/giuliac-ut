#!/usr/bin/python3 -I
"""Light the under-display fingerprint sensor while a finger is on it.

docs/stage4-hardware.md, item 6. The sensor is optical: the screen has to light the finger. The
vendor's HAL (OnePlus, AIDL IFingerprint: halHandlesDisplayTouches true,
halControlsIllumination false) gets the finger from the touch controller itself, then waits up
to 500 ms for "UI ready" and gives up without it. On Android, SystemUI shows the fingerprint
layer, the display driver switches the panel's local high brightness mode (local HBM: the panel
controller lights the spot itself) and sends UI ready to the fingerprint driver, which passes it
to the HAL over netlink. The display driver only does that for a frame carrying the fingerprint
layer flag, which Ubuntu Touch's compositor never sets, and this HAL ignores the AIDL
ISession.onUiReady() (an empty stub). So this does the display side:
- The trigger: while the HAL has the touch panel in fingerprint mode (during enrollment and
  authentication), the touch driver reports a finger on the sensor to the display driver, which
  logs "[OFP]...tp touchdown" and "tp touchup" (oplus_ofp_touchpanel_event_notifier_call).
  These go on to the HAL over netlink too, which only the kernel side can see, so this follows
  the kernel log (/dev/kmsg). Outside fingerprint mode there are no such lines.
- Finger down: 1 to /sys/kernel/oplus_display/notify_fppress and hbm (on this panel, hbm sends
  the panel's "local HBM pressed icon on" command), two frames, then the fingerprint driver's
  UI ready message to the HAL's netlink socket (protocol 25), as the kernel sends it:
  struct fingerprint_message_t { int module = E_FP_LCD (1); int event = E_FP_EVENT_UI_READY
  (6); int in_size; char in_buf[128]; int out_size; char out_buf[128]; }
  (oplus fp_driver: fp_netlink.c, fingerprint_event.h).
- Finger up: 0 to both, and E_FP_EVENT_UI_DISAPPEAR (7). The kernel logs "tp touchup" only while
  the touch panel is still in fingerprint mode, and the HAL takes it out of that mode as soon as a
  capture is done, so a lift after a capture often goes unlogged (the spot stayed lit). So the
  touchscreen itself (input device "touchpanel", 16 units per pixel) is watched as well: the spot
  goes off once no contact is on the sensor circle (x 632, y 2520, radius 97 px, from the HAL's
  getSensorProps), and in any case after MAX_LIT_S.
- The netlink socket is opened when it is first needed: the protocol only exists once the HAL
  has started the fingerprint driver's netlink ("Protocol not supported" before).
"""
import os
import select
import socket
import struct
import time

KMSG = "/dev/kmsg"
TOUCH = "oplus_ofp_touchpanel_event_notifier_call"
FPPRESS = "/sys/kernel/oplus_display/notify_fppress"
HBM = "/sys/kernel/oplus_display/hbm"
NETLINK_FP = 25                     # NETLINKROUTE in the fingerprint driver
E_FP_LCD = 1
E_FP_EVENT_UI_READY, E_FP_EVENT_UI_DISAPPEAR = 6, 7
MESSAGE = struct.Struct("=iii128si128s")    # fingerprint_message_t, 272 bytes
SETTLE_S = 0.02                     # about two frames at 120 Hz
MAX_LIT_S = 2.0
TOUCH_NAME = "touchpanel"
SENSOR_X, SENSOR_Y, SENSOR_R = 632, 2520, 97        # pixels
UNITS_PER_PIXEL = 16
TOLERANCE = 2.5                     # generous: a finger near the circle still counts as on it
EVENT = struct.Struct("llHHi")
EV_SYN, EV_ABS = 0, 3
ABS_MT_SLOT, ABS_MT_POSITION_X, ABS_MT_POSITION_Y, ABS_MT_TRACKING_ID = 0x2F, 0x35, 0x36, 0x39


def log(msg):
    print(msg, flush=True)


def write(path, value):
    try:
        with open(path, "w") as f:
            f.write(value)
    except OSError as e:
        log("%s: %s" % (path, e))


def hal_portid(own):
    """The HAL's socket on the fingerprint driver's netlink protocol: not the kernel's (port 0)
    and not this helper's own (bound with port 0, the kernel gives it this process's id)."""
    with open("/proc/net/netlink") as f:
        for line in f.readlines()[1:]:
            fields = line.split()
            port = int(fields[2])
            if int(fields[1]) == NETLINK_FP and port not in (0, own):
                return port
    return None


class Hal:
    def __init__(self):
        self.sock = None

    def tell(self, event):
        try:
            if self.sock is None:
                self.sock = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, NETLINK_FP)
                self.sock.bind((0, 0))
            portid = hal_portid(self.sock.getsockname()[0])
            if portid is None:
                return "no HAL socket"
            payload = MESSAGE.pack(E_FP_LCD, event, 0, b"", 0, b"")
            header = struct.pack("=IHHII", 16 + len(payload), 0, 0, 0, 0)
            self.sock.sendto(header + payload, (portid, 0))
            return "sent to %d" % portid
        except OSError as e:
            if self.sock is not None:
                self.sock.close()
            self.sock = None
            return str(e)


class Touchscreen:
    """Whether a contact is on the sensor circle."""

    def __init__(self):
        self.fd = None
        for name in sorted(os.listdir("/sys/class/input")):
            try:
                with open("/sys/class/input/%s/device/name" % name) as f:
                    if name.startswith("event") and f.read().strip() == TOUCH_NAME:
                        self.fd = os.open("/dev/input/" + name, os.O_RDONLY | os.O_NONBLOCK)
                        break
            except OSError:
                pass
        if self.fd is None:
            log("no %s input device: the spot goes off on the kernel's touch up or the timeout only" % TOUCH_NAME)
        self.slots = {}
        self.cur = 0
        self.cx, self.cy = SENSOR_X * UNITS_PER_PIXEL, SENSOR_Y * UNITS_PER_PIXEL
        self.r2 = (SENSOR_R * UNITS_PER_PIXEL * TOLERANCE) ** 2

    def read(self):
        """Reads what is pending; returns True when a report (EV_SYN) was among it."""
        synced = False
        try:
            data = os.read(self.fd, EVENT.size * 64)
        except BlockingIOError:
            return False
        for i in range(0, len(data) - EVENT.size + 1, EVENT.size):
            _, _, typ, code, val = EVENT.unpack_from(data, i)
            if typ == EV_ABS:
                if code == ABS_MT_SLOT:
                    self.cur = val
                elif code == ABS_MT_TRACKING_ID:
                    if val < 0:
                        self.slots.pop(self.cur, None)
                    else:
                        self.slots[self.cur] = [None, None]
                elif code in (ABS_MT_POSITION_X, ABS_MT_POSITION_Y) and self.cur in self.slots:
                    self.slots[self.cur][0 if code == ABS_MT_POSITION_X else 1] = val
            elif typ == EV_SYN:
                synced = True
        return synced

    def on_sensor(self):
        return any(x is not None and y is not None and
                   (x - self.cx) ** 2 + (y - self.cy) ** 2 <= self.r2
                   for x, y in self.slots.values())


def main():
    hal = Hal()
    touch = Touchscreen()
    kmsg = os.open(KMSG, os.O_RDONLY | os.O_NONBLOCK)
    os.lseek(kmsg, 0, os.SEEK_END)              # only what is logged from now on
    fds = [kmsg] + ([touch.fd] if touch.fd is not None else [])
    lit_since = None

    def off(why):
        nonlocal lit_since
        write(HBM, "0")
        write(FPPRESS, "0")
        lit_since = None
        log("%s: off, UI disappear %s" % (why, hal.tell(E_FP_EVENT_UI_DISAPPEAR)))

    log("following %s for the touch panel's fingerprint touches" % KMSG)
    while True:
        timeout = None if lit_since is None else max(0.0, lit_since + MAX_LIT_S - time.monotonic())
        ready, _, _ = select.select(fds, [], [], timeout)
        if not ready:                           # lit for too long: the operation has ended
            off("no touch up after %.0f s" % MAX_LIT_S)
            continue
        if touch.fd in ready and touch.read() and lit_since is not None and not touch.on_sensor():
            off("finger left the sensor")
        if kmsg not in ready:
            continue
        try:
            record = os.read(kmsg, 8192).decode("utf-8", "replace").rstrip()
        except (BlockingIOError, BrokenPipeError):  # nothing yet, or records were overwritten
            continue
        if TOUCH not in record:
            continue
        if record.endswith("tp touchdown") and lit_since is None:
            t0 = time.monotonic()
            write(FPPRESS, "1")
            write(HBM, "1")
            time.sleep(SETTLE_S)
            res = hal.tell(E_FP_EVENT_UI_READY)
            lit_since = time.monotonic()
            log("finger down: lit, UI ready %s (%.0f ms)" % (res, (lit_since - t0) * 1000))
        elif record.endswith("tp touchup") and lit_since is not None:
            off("finger up")


if __name__ == "__main__":
    main()
