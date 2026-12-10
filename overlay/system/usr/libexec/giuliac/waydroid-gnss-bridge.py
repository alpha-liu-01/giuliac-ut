#!/usr/bin/python3 -I
"""Waydroid's GNSS HAL, fed by Ubuntu Touch's location service.

Android in Waydroid has no location of its own. The phone's GNSS HAL belongs to Ubuntu Touch
(lomiri-location-serviced, gps::Provider), and a HAL serves one client: passing it through would
let Android stop or take over Ubuntu Touch's GPS. Instead this daemon serves Android an AIDL
android.hardware.gnss.IGnss/default (version 2) in Waydroid's own service manager
(/dev/anbox-binder, as UBports' waydroid-sensord serves the sensors HAL) and, while Android asks
for fixes, takes them from lomiri-location-serviced on the system bus as any client would. Ubuntu
Touch's location toggle and its trust prompt apply to Android too (giuliac-ut
docs/stage8-waydroid.md, W6).

Android waits for a declared IGnss at boot (waitForVintfService), so the image declares it only
with WAYDROID_HOST_GNSS_BRIDGE=true, and this daemon must run whenever Waydroid does.

The AIDL interfaces (hardware/interfaces/gnss/aidl, frozen version 2):
  IGnss (here):            1 setCallback(IGnssCallback)  2 close()  14 start()  15 stop()
                           3-13, 21, 22 getExtension*: unsupported
                           16-20, 23-26: accepted, nothing to do
  IGnssCallback (Android): 1 gnssSetCapabilitiesCb(int)  2 gnssStatusCb(int)
                           4 gnssLocationCb(GnssLocation)  8 gnssSetSystemInfoCb(GnssSystemInfo)
lomiri-location-service's D-Bus protocol (dbus-cpp codecs, lomiri-location-service codec.h):
  CreateSessionForCriteria(b position, b altitude, b heading, b velocity, d horizontal accuracy,
  three optional doubles: b [d]) -> o; the service then calls UpdatePosition(d lat, d lon,
  b [d altitude], b [d horizontal accuracy], b [d vertical accuracy], x when), UpdateVelocity(d m/s,
  x) and UpdateHeading(d degrees, x) on the client's own object at that path.
"""
import os
import signal
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
import gbinder
from gi.repository import GLib

DEVICE = "/dev/anbox-binder"
SM_PROTOCOL = "aidl6"
RPC_PROTOCOL = "aidl3"
IGNSS = "android.hardware.gnss.IGnss"
CALLBACK = "android.hardware.gnss.IGnssCallback"
NAME = IGNSS + "/default"
VERSION = 2
HASH = "fc957f1d3d261d065ff5e5415f2d21caa79c310f"

SET_CALLBACK, CLOSE, START, STOP = 1, 2, 14, 15
NULLABLE_EXTENSIONS = (3, 7, 8, 9, 22)
EXTENSIONS = (4, 5, 6, 10, 11, 12, 13, 21)
NOTHING_TO_DO = (16, 17, 18, 19, 20, 23, 24, 25, 26)
GET_INTERFACE_HASH = 0x00fffffe
GET_INTERFACE_VERSION = 0x00ffffff
EX_NONE = 0
EX_UNSUPPORTED_OPERATION = -7

CB_SET_CAPABILITIES, CB_STATUS, CB_LOCATION, CB_SYSTEM_INFO = 1, 2, 4, 8
CAPABILITY_SCHEDULING = 1
SESSION_BEGIN, SESSION_END, ENGINE_ON, ENGINE_OFF = 1, 2, 3, 4
HAS_LAT_LONG, HAS_ALTITUDE, HAS_SPEED, HAS_BEARING = 0x1, 0x2, 0x4, 0x8
HAS_HORIZONTAL_ACCURACY, HAS_VERTICAL_ACCURACY = 0x10, 0x20
HAS_TIMESTAMP_NS, HAS_TIME_UNCERTAINTY_NS = 0x1, 0x2
SYSTEM_NAME = "Ubuntu Touch location service"

LOCATION_BUS_NAME = "com.lomiri.location.Service"
LOCATION_PATH = "/com/lomiri/location/Service"
LOCATION_IFACE = "com.lomiri.location.Service"
SESSION_IFACE = "com.lomiri.location.Service.Session"


def log(msg):
    print(msg, flush=True)


def string16_size(s):
    """Bytes a Parcel takes for writeString16: the length, the UTF-16 text and its terminator,
    padded to 4."""
    return 4 + ((len(s.encode("utf-16-le")) + 2 + 3) & ~3)


class Fix:
    def __init__(self):
        self.position = None   # (lat, lon, altitude or None, h acc or None, v acc or None)
        self.speed = None
        self.bearing = None


class Session(dbus.service.Object):
    """The client end of a lomiri-location-service session: the service calls these."""

    def __init__(self, bus, path, on_position):
        super().__init__(bus, path)
        self.on_position = on_position
        self.fix = Fix()
        self.updates = 0

    @staticmethod
    def optional(args, i):
        if bool(args[i]):
            return float(args[i + 1]), i + 2
        return None, i + 1

    @dbus.service.method(SESSION_IFACE)
    def UpdatePosition(self, *args):
        lat, lon = float(args[0]), float(args[1])
        alt, i = self.optional(args, 2)
        hacc, i = self.optional(args, i)
        vacc, i = self.optional(args, i)
        self.fix.position = (lat, lon, alt, hacc, vacc)
        self.updates += 1
        if self.updates == 1 or self.updates % 30 == 0:
            # never the coordinates in the log
            log("position update %d, accuracy %s m" % (
                self.updates, "%.0f" % hacc if hacc is not None else "unknown"))
        self.on_position(self.fix)

    @dbus.service.method(SESSION_IFACE)
    def UpdateVelocity(self, *args):
        self.fix.speed = float(args[0])

    @dbus.service.method(SESSION_IFACE)
    def UpdateHeading(self, *args):
        self.fix.bearing = float(args[0]) % 360.0


class Location:
    """lomiri-location-serviced: one session for the daemon's life, updates only while Android
    asks for fixes."""

    def __init__(self, on_position):
        self.bus = dbus.SystemBus()
        self.on_position = on_position
        self.session = None
        self.remote = None

    def call(self, method):
        try:
            getattr(self.remote, method)(dbus_interface=SESSION_IFACE)
        except dbus.DBusException as e:
            log("location service %s failed: %s" % (method, e.get_dbus_message()))
            return False
        return True

    def start(self):
        if self.session is None:
            try:
                service = self.bus.get_object(LOCATION_BUS_NAME, LOCATION_PATH)
                path = service.CreateSessionForCriteria(
                    True, False, False, False, 50.0, False, False, False,
                    dbus_interface=LOCATION_IFACE, signature="bbbbdbbb", timeout=60)
            except dbus.DBusException as e:
                log("location service: no session (%s)" % e.get_dbus_message())
                return
            self.session = Session(self.bus, path, self.on_position)
            self.remote = self.bus.get_object(LOCATION_BUS_NAME, path)
            log("location service: session %s" % path)
        for what in ("Position", "Velocity", "Heading"):
            self.call("Start%sUpdates" % what)

    def stop(self):
        if self.session is not None:
            for what in ("Position", "Velocity", "Heading"):
                self.call("Stop%sUpdates" % what)


class Gnss:
    # One service manager and one local object for the daemon's life, made once Waydroid's binder
    # device exists: python-gbinder 1.3.1 crashed when they were dropped and made again as
    # Waydroid's service manager died
    def __init__(self):
        self.sm = None
        self.local = None
        self.registered = False
        self.callback = None
        self.started = False
        self.location = Location(self.on_position)
        GLib.timeout_add_seconds(2, self.watch)

    # Waydroid's service manager comes and goes with each session; python-gbinder 1.3.1's
    # registration handler does not work (qcrilam-bridge.py), so look every 2 s. An error must
    # not end the timer: Android would then wait for this HAL forever
    def watch(self):
        try:
            self.look()
        except Exception as e:
            log("watch: %s" % e)
        return True

    def look(self):
        if self.sm is None:
            # Waydroid makes its binder devices usable by everyone only when its container
            # starts; until then they may exist but refuse this user
            if not os.access(DEVICE, os.R_OK | os.W_OK):
                return
            sm = gbinder.ServiceManager(DEVICE, SM_PROTOCOL, RPC_PROTOCOL)
            local = sm.new_local_object([IGNSS], self.handler)
            if local is None:
                return
            local.set_stability(gbinder.STABILITY_VINTF)
            self.sm, self.local = sm, local
        present = self.sm.is_present()
        if not present and self.registered:
            log("Waydroid's service manager is gone")
            self.registered = False
            self.drop_callback()
        elif present and not self.registered:
            status = self.sm.add_service_sync(NAME, self.local)
            if status != 0:
                log("registering %s failed (%s)" % (NAME, status))
            else:
                self.registered = True
                log("registered %s" % NAME)

    # python-gbinder 1.3.1's death handlers fail too (no notify_func_callback): Android's end is
    # known gone when a callback fails or the service manager disappears
    def drop_callback(self):
        self.stop_fixes()
        self.callback = None

    def stop_fixes(self):
        if self.started:
            self.started = False
            self.location.stop()

    def send(self, code, fill):
        if self.callback is None:
            return
        req = self.callback.new_request()
        fill(req)
        reply, status = self.callback.transact_sync_reply(code, req)
        if status != 0:
            log("callback %d failed (%s): Android's end is gone" % (code, status))
            self.drop_callback()

    def send_setup(self):
        def info(req):
            req.append_int32(1)
            req.append_int32(4 + 4 + string16_size(SYSTEM_NAME))
            req.append_int32(time.localtime().tm_year)
            req.append_string16(SYSTEM_NAME)
        self.send(CB_SET_CAPABILITIES, lambda r: r.append_int32(CAPABILITY_SCHEDULING))
        self.send(CB_SYSTEM_INFO, info)
        return False

    def on_position(self, fix):
        if not self.started or fix.position is None:
            return
        lat, lon, alt, hacc, vacc = fix.position
        flags = HAS_LAT_LONG
        flags |= HAS_ALTITUDE if alt is not None else 0
        flags |= HAS_SPEED if fix.speed is not None else 0
        flags |= HAS_BEARING if fix.bearing is not None else 0
        flags |= HAS_HORIZONTAL_ACCURACY if hacc is not None else 0
        flags |= HAS_VERTICAL_ACCURACY if vacc is not None else 0
        now_ms = int(time.time() * 1000)
        boot_ns = time.clock_gettime_ns(time.CLOCK_BOOTTIME)

        def location(req):
            req.append_int32(1)            # a GnssLocation follows
            req.append_int32(116)          # its size, this field included
            req.append_int32(flags)
            for v in (lat, lon, alt, fix.speed, fix.bearing, hacc, vacc, None, None):
                req.append_double(v if v is not None else 0.0)
            req.append_int64(now_ms)
            req.append_int32(1)            # an ElapsedRealtime follows
            req.append_int32(24)
            req.append_int32(HAS_TIMESTAMP_NS | HAS_TIME_UNCERTAINTY_NS)
            req.append_int64(boot_ns)
            req.append_double(1e6)         # 1 ms: the fix took a D-Bus hop to get here
        self.send(CB_LOCATION, location)

    def reply_ok(self, value=None):
        reply = self.local.new_reply()
        reply.append_int32(EX_NONE)
        if value is not None:
            value(reply)
        return reply, 0

    def handler(self, req, code, flags):
        if code == GET_INTERFACE_VERSION:
            return self.reply_ok(lambda r: r.append_int32(VERSION))
        if code == GET_INTERFACE_HASH:
            return self.reply_ok(lambda r: r.append_string16(HASH))
        if code == SET_CALLBACK:
            obj = req.init_reader().read_object()
            if obj is None:
                return self.reply_ok()
            self.drop_callback()
            self.callback = gbinder.Client(obj, CALLBACK)
            log("Android set its GNSS callback")
            GLib.idle_add(self.send_setup)
            return self.reply_ok()
        if code == CLOSE:
            self.stop_fixes()
            return self.reply_ok()
        if code == START:
            if not self.started:
                self.started = True
                log("Android asks for fixes")
                GLib.idle_add(lambda: self.send(CB_STATUS, lambda r: r.append_int32(SESSION_BEGIN)) or False)
                self.location.start()
            return self.reply_ok()
        if code == STOP:
            if self.started:
                log("Android stops asking for fixes")
                self.stop_fixes()
                GLib.idle_add(lambda: self.send(CB_STATUS, lambda r: r.append_int32(SESSION_END)) or False)
            return self.reply_ok()
        # python-gbinder 1.3.1 crashes writing a null object, so the @nullable extensions are
        # refused like the others; Android takes either as "not supported"
        if code in NULLABLE_EXTENSIONS or code in EXTENSIONS:
            reply = self.local.new_reply()
            reply.append_int32(EX_UNSUPPORTED_OPERATION & 0xffffffff)   # append_int32 is unsigned
            reply.append_string16("not supported")
            reply.append_int32(0)
            return reply, 0
        if code in NOTHING_TO_DO:
            return self.reply_ok()
        log("unknown transaction %d" % code)
        return None, -1


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
gnss = Gnss()
loop = GLib.MainLoop()
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, loop.quit)
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, loop.quit)
log("waiting for Waydroid's service manager on %s" % DEVICE)
loop.run()
sys.exit(0)
