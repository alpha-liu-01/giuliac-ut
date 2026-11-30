#!/usr/bin/python3 -I
"""The "game in front" interface: the vendor's clock caps lifted and a thermal balance level, for as
long as a game runs (UTDeck's port item P1; docs/stage3-display-performance.md, item 12).

What Android's performance HAL does for a game and nothing did here: the vendor caps the clocks until
a hint lifts them (/proc/sys/walt/sched_fmax_cap 1804800 2707200 2707200 2147483647: the A520s at 1.8
of 2.27 GHz, both A720 clusters at 2.7 of 3.15 and 2.96 GHz; set by the vendor's
init.kernel.post_boot-pineapple_default_2_3_2_1.sh, a resource of its perf HAL). The caps are lifted
through the vendor's own HAL (vendor.qti.hardware.perf2.IPerf/default, AIDL V1), with a perf lock
holding only the cap resources of the vendor's own "Performance mode" hint (0x1091 in
/vendor/etc/perf/perfboostsconfig.xml), at its values (uncapped): the maintainer's choice, 2026-11-30;
the rest of that hint (raised minimum clocks, LLCC, a uclamp boost) is left out. The HAL puts the
vendor's values back when the lock is released.

The thermal balance levels (UTDeck's stage 6.9): every level has the same two stages on the skin
sensor (55 and 62 C, the maintainer's values) and only changes which device gives way first:
  1 cpu-max   the GPU, the A720s and the A520s at 55 C; the X4 at 62 C, never below 2.5 GHz (the
              rules at boot, the vendor path's own file from the Halium overlay)
  2 cpu       the GPU and the A520s at 55 C; the A720s and the X4 at 62 C, down to a middle step
  3 balanced  every device at 55 C
  4 gpu       the A520s and the A720s at 55 C, the X4 too down to a middle step; the GPU at 62 C
  5 gpu-max   the X4, the A720s and the A520s at 55 C; the GPU at 62 C, never below 680 MHz
The levels' files are in /usr/share/giuliac/thermal-engine. A switch stops the vendor's
thermal-engine (Android init's service, through the container), binds the level's file over
/vendor/etc/thermal-engine.conf (the bind of level 1 stays under it), sets the five devices it steers
back to no limit (the engine does not release a device it stops controlling, item 23), and starts it.

On the system bus as io.github.alphaliu01.utdeck.Performance1 (/io/github/alphaliu01/utdeck/Performance1),
in UTDeck's namespace so that any port can offer it:
  property Version (u): 1
  property Levels (a(us)): each level as (number, name), as above
  property Level (u): the level in force now (1 without a game)
  property Boosting (b): whether the caps are lifted now
  method Hold(u level, u pid) -> (u id): a game comes to the front, with its level (0: the port's
    default, 1). The caps are lifted and the level set until process pid exits (pid 0: until the
    caller leaves the bus) or Release(id); the newest hold's level wins, and after the last one the
    caps and level 1 come back
  method Release(u id)
  signal org.freedesktop.DBus.Properties.PropertiesChanged when Level or Boosting changes
Started by D-Bus on the first call (giuliac-performance.service); it ends 5 minutes after the last
hold. Its state is in /run/giuliac-performance.json, so that a restart (or ExecStopPost, with
--reset, after a crash) releases a lock and a level it left behind.
From a shell: busctl call io.github.alphaliu01.utdeck.Performance1 /io/github/alphaliu01/utdeck/Performance1
io.github.alphaliu01.utdeck.Performance1 Hold uu 1 0 (held while busctl runs: use a pid instead).
"""
import json
import os
import subprocess
import sys
import threading
import time

BUS_NAME = "io.github.alphaliu01.utdeck.Performance1"
OBJECT_PATH = "/io/github/alphaliu01/utdeck/Performance1"
INTERFACE = BUS_NAME
IDLE_S = 300
STATE = "/run/giuliac-performance.json"

PERF_NAME = "vendor.qti.hardware.perf2.IPerf/default"
PERF_IFACE = "vendor.qti.hardware.perf2.IPerf"
PERF_LOCK_ACQUIRE, PERF_LOCK_RELEASE = 11, 13   # transaction codes (BpPerf, V1)
# The cap resources of the vendor's Performance mode (0x1091), at its values: MPCTLV3_SCHED_FMAX_CAP
# for the BIG, LITTLE, PRIME and TITANIUM clusters, and MPCTLV3_SCHED_MAX_FREQ_PARTIAL_HALT.
CAP_RESOURCES = [0x43C1C000, 0x7FFFFFFF, 0x43C1C100, 0x7FFFFFFF, 0x43C1C200, 0x7FFFFFFF,
                 0x43C1C300, 0x7FFFFFFF, 0x43C20000, 0x7FFFFFFF]

LEVELS = [(1, "cpu-max"), (2, "cpu"), (3, "balanced"), (4, "gpu"), (5, "gpu-max")]
LEVEL_DIR = "/usr/share/giuliac/thermal-engine"
ENGINE_CONF = "/android/vendor/etc/thermal-engine.conf"
ENGINE_SERVICE = "thermal-engine"
ENGINE_DEVICES = ("cpu-cluster0", "cpu-cluster1", "cpu-cluster2", "cpu-cluster3", "gpu")
ANDROID = ["lxc-attach", "-n", "android", "--"]


def log(msg):
    print(msg, flush=True)


def level_file(level):
    name = dict(LEVELS)[level]
    return "%s/level%d-%s.conf" % (LEVEL_DIR, level, name)


class PerfHal:
    """The vendor's perf HAL, through libgbinder (as the display service reaches its HAL)."""

    def __init__(self):
        import gbinder
        sm = gbinder.ServiceManager("/dev/binder")
        remote, status = sm.get_service_sync(PERF_NAME)
        if remote is None:
            raise RuntimeError("%s not found (status %d)" % (PERF_NAME, status))
        self.client = gbinder.Client(remote, PERF_IFACE)
        self.sm, self.remote = sm, remote

    def _reserved(self, req):
        # what the vendor's own client (libqti-perfd-client.so) sends: the caller's tid and pid
        req.append_int32(2)
        req.append_int32(threading.get_native_id())
        req.append_int32(os.getpid())

    def _call(self, code, fill, want_int):
        req = self.client.new_request()
        fill(req)
        reply, status = self.client.transact_sync_reply(code, req)
        if status != 0 or reply is None:
            raise RuntimeError("perf HAL transaction %d failed (status %d)" % (code, status))
        r = reply.init_reader()
        ok, exc = r.read_int32()
        if not ok or exc != 0:
            raise RuntimeError("perf HAL transaction %d: exception %s" % (code, exc))
        if want_int:
            ok, value = r.read_int32()
            if not ok:
                raise RuntimeError("perf HAL transaction %d: no result" % code)
            return value
        return None

    def lift_caps(self):
        """perfLockAcquire(handle 0, duration 0 (until released), the cap resources) -> handle."""
        def fill(req):
            req.append_int32(0)
            req.append_int32(0)
            req.append_int32(len(CAP_RESOURCES))
            for v in CAP_RESOURCES:
                req.append_int32(v)
            self._reserved(req)
        handle = self._call(PERF_LOCK_ACQUIRE, fill, True)
        if handle <= 0:
            raise RuntimeError("perf lock refused (%d)" % handle)
        return handle

    def release(self, handle):
        def fill(req):
            req.append_int32(handle)
            self._reserved(req)
        self._call(PERF_LOCK_RELEASE, fill, False)


def android(*args):
    return subprocess.run(ANDROID + list(args), capture_output=True, text=True, timeout=10)


def engine_state():
    return android("/system/bin/getprop", "init.svc." + ENGINE_SERVICE).stdout.strip()


def wait_engine(want, seconds=10):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if engine_state() == want:
            return True
        time.sleep(0.2)
    return False


def binds_on(path):
    """How many mounts sit on path (1: the Halium overlay's level 1 only)."""
    n = 0
    with open("/proc/self/mountinfo") as f:
        for line in f:
            if line.split()[4] == path:
                n += 1
    return n


def reset_devices():
    done = []
    for d in sorted(os.listdir("/sys/class/thermal")):
        if not d.startswith("cooling_device"):
            continue
        base = "/sys/class/thermal/" + d
        try:
            with open(base + "/type") as f:
                kind = f.read().strip()
            if kind in ENGINE_DEVICES:
                with open(base + "/cur_state", "w") as f:
                    f.write("0\n")
                done.append(kind)
        except OSError as e:
            log("cooling device %s: %s" % (d, e))
    return done


def set_level(level):
    """Load the level's rules into the vendor's thermal-engine (see the top)."""
    android("/system/bin/setprop", "ctl.stop", ENGINE_SERVICE)
    if not wait_engine("stopped"):
        log("thermal-engine did not stop; level %d not set" % level)
        android("/system/bin/setprop", "ctl.start", ENGINE_SERVICE)
        raise RuntimeError("thermal-engine did not stop")
    try:
        while binds_on(ENGINE_CONF) > 1:
            subprocess.run(["umount", ENGINE_CONF], check=True)
        if level != 1:
            subprocess.run(["mount", "--bind", level_file(level), ENGINE_CONF], check=True)
        reset_devices()
    finally:
        android("/system/bin/setprop", "ctl.start", ENGINE_SERVICE)
    if not wait_engine("running"):
        raise RuntimeError("thermal-engine did not start again")


def save(state):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, STATE)


def reset(hal_factory=PerfHal):
    """Put back what a previous run left: its perf lock and its level."""
    try:
        with open(STATE) as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    if state.get("handle"):
        try:
            hal_factory().release(int(state["handle"]))
            log("released the perf lock %d left by a previous run" % state["handle"])
        except Exception as e:  # the HAL may have restarted, which drops its locks anyway
            log("perf lock %s not released: %s" % (state["handle"], e))
    if state.get("level", 1) != 1 or binds_on(ENGINE_CONF) > 1:
        set_level(1)
        log("thermal level 1 put back after a previous run")
    try:
        os.unlink(STATE)
    except OSError:
        pass


def main_service():
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib

    class Performance(dbus.service.Object):
        def __init__(self, bus, loop):
            super().__init__(bus, OBJECT_PATH)
            self.bus, self.loop = bus, loop
            self.hal = None
            self.handle = 0
            self.level = 1
            self.holds = {}          # id -> (level, unwatch)
            self.order = []          # ids, oldest first
            self.next_id = 1
            self.idle = None
            self.rearm()

        def rearm(self):
            if self.idle is not None:
                GLib.source_remove(self.idle)
                self.idle = None
            if not self.holds:
                self.idle = GLib.timeout_add_seconds(IDLE_S, self.loop.quit)

        def props(self):
            return {"Version": dbus.UInt32(1),
                    "Levels": dbus.Array([dbus.Struct((dbus.UInt32(n), dbus.String(s)), signature="us")
                                          for n, s in LEVELS], signature="(us)"),
                    "Level": dbus.UInt32(self.level),
                    "Boosting": dbus.Boolean(self.handle > 0)}

        def apply(self):
            """Make the caps and the level match the holds."""
            before = (self.level, self.handle > 0)
            want = self.holds[self.order[-1]][0] if self.order else 1
            if self.order and not self.handle:
                if self.hal is None:
                    self.hal = PerfHal()
                self.handle = self.hal.lift_caps()
                log("caps lifted (perf lock %d)" % self.handle)
            if want != self.level:
                set_level(want)
                log("thermal level %d (%s)" % (want, dict(LEVELS)[want]))
                self.level = want
            if not self.order and self.handle:
                try:
                    self.hal.release(self.handle)
                    log("caps back (perf lock %d released)" % self.handle)
                finally:
                    self.handle = 0
            save({"handle": self.handle, "level": self.level})
            now = (self.level, self.handle > 0)
            if now != before:
                self.PropertiesChanged(INTERFACE, {"Level": dbus.UInt32(self.level),
                                                   "Boosting": dbus.Boolean(self.handle > 0)}, [])

        def release_hold(self, hid, why):
            entry = self.holds.pop(hid, None)
            if entry is None:
                return False
            self.order.remove(hid)
            entry[1]()
            log("hold %d ended: %s" % (hid, why))
            try:
                self.apply()
            except Exception as e:
                log("after hold %d: %s" % (hid, e))
            self.rearm()
            return True

        @dbus.service.method(INTERFACE, in_signature="uu", out_signature="u", sender_keyword="sender")
        def Hold(self, level, pid, sender=None):
            level, pid = int(level) or 1, int(pid)
            if level not in dict(LEVELS):
                raise dbus.exceptions.DBusException("no level %d (1 to %d)" % (level, len(LEVELS)),
                                                    name=INTERFACE + ".Error.InvalidLevel")
            hid = self.next_id
            if pid > 0:
                try:
                    pidfd = os.pidfd_open(pid)
                except OSError as e:
                    raise dbus.exceptions.DBusException("process %d: %s" % (pid, e.strerror),
                                                        name=INTERFACE + ".Error.InvalidProcess")
                src = GLib.io_add_watch(pidfd, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR,
                                        lambda *a: (self.release_hold(hid, "process %d ended" % pid), False)[1])

                def unwatch():
                    GLib.source_remove(src)
                    os.close(pidfd)
            else:
                match = self.bus.watch_name_owner(
                    sender, lambda owner: owner or self.release_hold(hid, "%s left the bus" % sender))
                unwatch = match.cancel
            self.next_id += 1
            self.holds[hid] = (level, unwatch)
            self.order.append(hid)
            log("hold %d: level %d for %s" % (hid, level, "process %d" % pid if pid > 0 else sender))
            try:
                self.apply()
            except Exception as e:
                self.holds.pop(hid)
                self.order.remove(hid)
                unwatch()
                try:
                    self.apply()
                except Exception as e2:
                    log("after a failed hold: %s" % e2)
                raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.Failed")
            self.rearm()
            return dbus.UInt32(hid)

        @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
        def Release(self, hid):
            if not self.release_hold(int(hid), "Release"):
                raise dbus.exceptions.DBusException("no hold %d" % hid, name=INTERFACE + ".Error.NoHold")

        @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
        def Get(self, interface, name):
            props = self.props() if interface == INTERFACE else {}
            if name not in props:
                raise dbus.exceptions.DBusException("no property %s.%s" % (interface, name),
                                                    name="org.freedesktop.DBus.Error.UnknownProperty")
            return props[name]

        @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
        def GetAll(self, interface):
            return self.props() if interface == INTERFACE else {}

        @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
        def PropertiesChanged(self, interface, changed, invalidated):
            pass

        @dbus.service.method(dbus.INTROSPECTABLE_IFACE, in_signature="", out_signature="s")
        def Introspect(self):
            return """<node>
  <interface name="%s">
    <method name="Hold"><arg name="level" type="u" direction="in"/><arg name="pid" type="u" direction="in"/><arg name="id" type="u" direction="out"/></method>
    <method name="Release"><arg name="id" type="u" direction="in"/></method>
    <property name="Version" type="u" access="read"/>
    <property name="Levels" type="a(us)" access="read"/>
    <property name="Level" type="u" access="read"/>
    <property name="Boosting" type="b" access="read"/>
  </interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
    <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
    <signal name="PropertiesChanged"><arg type="s"/><arg type="a{sv}"/><arg type="as"/></signal>
  </interface>
</node>""" % INTERFACE

    reset()
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    loop = GLib.MainLoop()
    service = Performance(bus, loop)
    name = dbus.service.BusName(BUS_NAME, bus)  # noqa: F841 (held for the service's lifetime)
    loop.run()
    # the idle timeout ends the loop only without holds, so the caps and level 1 are back already
    if service.handle or service.level != 1:
        service.order.clear()
        service.holds.clear()
        service.apply()
    try:
        os.unlink(STATE)
    except OSError:
        pass


def main():
    if sys.argv[1:] == ["--reset"]:
        reset()
        return 0
    main_service()
    return 0


if __name__ == "__main__":
    sys.exit(main())
