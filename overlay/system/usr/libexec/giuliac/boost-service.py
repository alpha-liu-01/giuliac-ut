#!/usr/bin/python3 -I
"""UTDeck's CPU boost on a kernel that refuses it to normal users (docs/stage3-display-performance.md,
item 12).

UTDeck's boost (its utdeck-boost.py) sets uclamp_min on a running game's threads, which makes the
scheduler run them on the big cores at a higher clock. This phone's Android 6.1 kernel refuses clamp
changes without CAP_SYS_NICE ("Can't change util-clamps" in user_check_sched_setscheduler), so the
boost failed with EPERM on every thread; set as root, it gave Stray 25 to 30 % more frames.

On the system bus as io.github.alphaliu01.utdeck.Boost1 (/io/github/alphaliu01/utdeck/Boost1), in
UTDeck's namespace so that any port with such a kernel can offer it:
  method ClampThreads(u util_min, au tids) -> (u done, u refused): sets uclamp_min (0 to 1024) on
    each thread, keeping its policy, nice value and uclamp_max as UTDeck's own call does. Only
    threads whose real and effective user are the caller's: it does nothing a user could not do
    to their own threads on a kernel without that check.
Started by D-Bus on the first call (giuliac-boost.service); it ends after 5 minutes without one.
"""
import ctypes
import os
import struct
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

BUS_NAME = "io.github.alphaliu01.utdeck.Boost1"
OBJECT_PATH = "/io/github/alphaliu01/utdeck/Boost1"
INTERFACE = BUS_NAME
IDLE_S = 300
SYS_sched_setattr = 274                         # aarch64
FLAGS = 0x08 | 0x10 | 0x20                      # KEEP_POLICY | KEEP_PARAMS | UTIL_CLAMP_MIN
libc = ctypes.CDLL(None, use_errno=True)


def log(msg):
    print(msg, flush=True)


def owner(tid):
    """(real uid, effective uid) of a thread, or None."""
    try:
        with open("/proc/%d/status" % tid) as f:
            for line in f:
                if line.startswith("Uid:"):
                    ids = line.split()
                    return int(ids[1]), int(ids[2])
    except (OSError, ValueError, IndexError):
        pass
    return None


def nice_of(tid):
    with open("/proc/%d/stat" % tid) as f:
        stat = f.read()
    return int(stat[stat.rindex(")") + 2:].split()[16])


class Boost(dbus.service.Object):
    def __init__(self, bus, loop):
        super().__init__(bus, OBJECT_PATH)
        self.bus, self.loop, self.idle = bus, loop, None
        self.rearm()

    def rearm(self):
        if self.idle is not None:
            GLib.source_remove(self.idle)
        self.idle = GLib.timeout_add_seconds(IDLE_S, self.loop.quit)

    @dbus.service.method(INTERFACE, in_signature="uau", out_signature="uu", sender_keyword="sender")
    def ClampThreads(self, util_min, tids, sender=None):
        self.rearm()
        util = int(util_min)
        if not 0 <= util <= 1024:
            raise dbus.exceptions.DBusException("util_min %d out of 0 to 1024" % util,
                                                name=INTERFACE + ".Error.InvalidValue")
        uid = int(self.bus.get_unix_user(sender))
        done = refused = 0
        for tid in tids:
            tid = int(tid)
            if owner(tid) != (uid, uid):
                refused += 1
                continue
            try:
                attr = ctypes.create_string_buffer(
                    struct.pack("=IIQiIQQQII", 56, 0, FLAGS, nice_of(tid), 0, 0, 0, 0, util, 1024), 56)
            except (OSError, ValueError, IndexError):
                refused += 1                    # the thread has ended
                continue
            if libc.syscall(SYS_sched_setattr, tid, attr, 0) == 0:
                done += 1
            else:
                refused += 1
        log("uid %d: uclamp_min %d on %d threads, %d refused" % (uid, util, done, refused))
        return dbus.UInt32(done), dbus.UInt32(refused)

    @dbus.service.method(dbus.INTROSPECTABLE_IFACE, in_signature="", out_signature="s")
    def Introspect(self):
        return """<node>
  <interface name="%s">
    <method name="ClampThreads"><arg name="util_min" type="u" direction="in"/><arg name="tids" type="au" direction="in"/><arg name="done" type="u" direction="out"/><arg name="refused" type="u" direction="out"/></method>
  </interface>
</node>""" % INTERFACE


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    loop = GLib.MainLoop()
    Boost(bus, loop)
    name = dbus.service.BusName(BUS_NAME, bus)  # noqa: F841 (held for the service's lifetime)
    loop.run()


if __name__ == "__main__":
    sys.exit(main())
