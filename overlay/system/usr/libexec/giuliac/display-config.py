#!/usr/bin/python3 -I
"""The panel's refresh rate, switched live through the vendor's display config service.

docs/stage3-display-performance.md, item 3, design step 1. The vendor's
vendor.qti.hardware.display.config.IDisplayConfig/default (AIDL, V11; the service Qualcomm's own
framework uses) switches the panel between its modes while everything runs: setActiveConfig
takes effect at the composer's next commit, and refreshScreen makes the composer ask its client
for a frame (Mir answers that request with patch 0002 of tools/mir-android2-platform, and follows
the new rate with patch 0001; apps follow it with tools/qtubuntu's patch).

On the system bus as io.giuliac.Display1 (/io/giuliac/Display1):
  property RefreshRates (au): the panel's rates, ascending (60, 90, 120 on this panel)
  property RefreshRate (u): the rate of the composer's active config
  method SetRefreshRate(u hz): switch now, and keep it as the rate set at every boot
  signal org.freedesktop.DBus.Properties.PropertiesChanged when the rate changes
From a shell: busctl call io.giuliac.Display1 /io/giuliac/Display1 io.giuliac.Display1
SetRefreshRate u 60 (or busctl get-property ... RefreshRate).

Only the vendor's own modes are set, through the vendor's own service. The chosen rate is kept in
/var/lib/misc/giuliac-refresh-rate (on Ubuntu Touch's persistent writable list); without it the
panel stays at the composer's start config (120 Hz on this panel).
"""
import os
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
import gbinder
from gi.repository import GLib

HAL = "vendor.qti.hardware.display.config.IDisplayConfig"
PRIMARY = 1                       # DisplayType.PRIMARY
# Transaction numbers of IDisplayConfig V11, from the vendor's
# vendor.qti.hardware.display.config-V11-ndk.so (BpDisplayConfig)
TX_GET_CONFIG_COUNT = 4           # getConfigCount(DisplayType) -> int
TX_GET_ACTIVE_CONFIG = 5          # getActiveConfig(DisplayType) -> int
TX_SET_ACTIVE_CONFIG = 6          # setActiveConfig(DisplayType, int config)
TX_GET_DISPLAY_ATTRIBUTES = 7     # getDisplayAttributes(int config, DisplayType) -> Attributes
TX_REFRESH_SCREEN = 11            # refreshScreen()
BUS_NAME = "io.giuliac.Display1"
OBJECT_PATH = "/io/giuliac/Display1"
INTERFACE = "io.giuliac.Display1"
STATE = "/var/lib/misc/giuliac-refresh-rate"
WAIT_S = 120


def log(msg):
    print(msg, flush=True)


class DisplayConfig:
    """The vendor's IDisplayConfig, through libgbinder (/dev/binder, as the container uses it)."""

    def __init__(self):
        self.sm = gbinder.ServiceManager("/dev/binder")
        self.client = None

    def connect(self, wait_s=WAIT_S):
        deadline = time.monotonic() + wait_s
        while True:
            remote, _ = self.sm.get_service_sync(HAL + "/default")
            if remote is not None:
                self.client = gbinder.Client(remote, HAL)
                return
            if time.monotonic() > deadline:
                raise RuntimeError("%s/default did not appear in %d s" % (HAL, wait_s))
            time.sleep(1)

    def call(self, code, *ints):
        """One transaction; returns the reply's reader after the AIDL exception code."""
        for attempt in (1, 2):
            if self.client is None:
                self.connect()
            req = self.client.new_request()
            for i in ints:
                req.append_int32(i)
            reply, status = self.client.transact_sync_reply(code, req)
            if reply is not None:
                r = reply.init_reader()
                exception = r.read_int32()[1]
                if exception != 0:
                    raise RuntimeError("transaction %d: exception %d" % (code, exception))
                return r
            # The service may have restarted with the container: connect again once
            log("transaction %d failed (status %s), reconnecting" % (code, status))
            self.client = None
        raise RuntimeError("transaction %d failed" % code)

    def config_count(self):
        return self.call(TX_GET_CONFIG_COUNT, PRIMARY).read_int32()[1]

    def active_config(self):
        return self.call(TX_GET_ACTIVE_CONFIG, PRIMARY).read_int32()[1]

    def vsync_period_ns(self, config):
        r = self.call(TX_GET_DISPLAY_ATTRIBUTES, config, PRIMARY)
        r.read_int32()                          # non-null marker
        r.read_int32()                          # parcelable size
        return r.read_int32()[1]                # Attributes.vsyncPeriod (ns)

    def set_active_config(self, config):
        self.call(TX_SET_ACTIVE_CONFIG, PRIMARY, config)

    def refresh_screen(self):
        self.call(TX_REFRESH_SCREEN)


class Display(dbus.service.Object):
    def __init__(self, bus, hal):
        super().__init__(bus, OBJECT_PATH)
        self.hal = hal
        self.rates = {}                         # Hz -> config index (the first one with that rate)
        self.hz_of = {}                         # config index -> Hz
        for cfg in range(hal.config_count()):
            period = hal.vsync_period_ns(cfg)
            if period <= 0:
                continue
            hz = round(1e9 / period)
            self.hz_of[cfg] = hz
            self.rates.setdefault(hz, cfg)
        log("panel rates: %s" % ", ".join("%d Hz (config %d)" % (hz, cfg)
                                          for hz, cfg in sorted(self.rates.items())))

    def current_rate(self):
        return self.hz_of.get(self.hal.active_config(), 0)

    def apply(self, hz):
        if hz not in self.rates:
            raise ValueError("%d Hz is not one of the panel's rates %s" % (hz, sorted(self.rates)))
        before = self.current_rate()
        self.hal.set_active_config(self.rates[hz])
        # The new mode takes effect at the composer's next commit: ask for one
        self.hal.refresh_screen()
        now = self.current_rate()
        if now != hz:
            raise RuntimeError("asked for %d Hz, the composer reports %d Hz" % (hz, now))
        if now != before:
            self.PropertiesChanged(INTERFACE, {"RefreshRate": dbus.UInt32(now)}, [])
        log("refresh rate %d Hz (was %d Hz)" % (now, before))

    @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
    def SetRefreshRate(self, hz):
        hz = int(hz)
        try:
            self.apply(hz)
        except ValueError as e:
            raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.InvalidRate")
        except RuntimeError as e:
            raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.Failed")
        save(hz)

    def props(self):
        return {"RefreshRates": dbus.Array([dbus.UInt32(h) for h in sorted(self.rates)], signature="u"),
                "RefreshRate": dbus.UInt32(self.current_rate())}

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        if interface != INTERFACE or name not in ("RefreshRates", "RefreshRate"):
            raise dbus.exceptions.DBusException("no property %s.%s" % (interface, name),
                                                name="org.freedesktop.DBus.Error.UnknownProperty")
        return self.props()[name]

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
    <method name="SetRefreshRate"><arg name="hz" type="u" direction="in"/></method>
    <property name="RefreshRates" type="au" access="read"/>
    <property name="RefreshRate" type="u" access="read"/>
  </interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
    <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
    <signal name="PropertiesChanged"><arg type="s"/><arg type="a{sv}"/><arg type="as"/></signal>
  </interface>
</node>""" % INTERFACE


def saved():
    try:
        with open(STATE) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def save(hz):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        f.write("%d\n" % hz)
    os.replace(tmp, STATE)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    hal = DisplayConfig()
    hal.connect()
    bus = dbus.SystemBus()
    display = Display(bus, hal)
    want = saved()
    if want is not None:
        try:
            display.apply(want)
        except (ValueError, RuntimeError) as e:
            log("saved rate %d Hz not applied: %s" % (want, e))
    log("refresh rate %d Hz at start" % display.current_rate())
    name = dbus.service.BusName(BUS_NAME, bus)  # noqa: F841 (held for the service's lifetime)
    GLib.MainLoop().run()


if __name__ == "__main__":
    sys.exit(main())
