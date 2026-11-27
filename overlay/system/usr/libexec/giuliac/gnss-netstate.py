#!/usr/bin/python3 -I
"""Tell Qualcomm's GNSS stack about the network, as Android's framework does.

docs/stage4-hardware.md, item 5 (GNSS). xtra-daemon (Qualcomm's GNSS assistance agent: XTRA
orbit data and network time, injected into the modem's GNSS engine) only downloads while the
HAL believes there is a data connection ("isCon:0" otherwise). On Android the framework
(GnssNetworkConnectivityHandler) reports every connectivity change through IAGnssRil; here
the state comes from NetworkManager.

From stone-ut (the same maintainer's stone port, usr/lib/stone/gnss-netstate.py), changed for
the AIDL HAL (android.hardware.gnss.IGnss/default on /dev/binder; stone's is HIDL):
- IGnss.getExtensionAGnssRil() is transaction 11, IAGnssRil.updateNetworkState(in
  NetworkAttributes) transaction 4. NetworkAttributes: long networkHandle, boolean
  isConnected, int capabilities (NOT_METERED 1, NOT_ROAMING 2), String apn.
- networkHandle is always 0, Android's "default network": Qualcomm's network layer
  (libpal_net_if.so) resolves names on the network with that handle, and an invented handle
  made every lookup fail ("DNS resolution ... failed with ret code 11").
- Wi-Fi and Ethernet are reported not metered, mobile data metered; roaming is not looked at
  (reported as not roaming), as stone reports it.
- xtra-daemon already runs at boot here, so persist.sys.xtra-daemon.enabled is not set.

Sent at start, on every NetworkManager State or PrimaryConnectionType change, whenever the GNSS
HAL registers again (HAL restart), and every 10 minutes. lomiri-location-service owns the IGnss
callbacks; this only uses the IAGnssRil extension, which does not touch them.
"""
import sys

import dbus
import dbus.mainloop.glib
import gbinder
from gi.repository import GLib

IGNSS = "android.hardware.gnss.IGnss"
IAGNSSRIL = "android.hardware.gnss.IAGnssRil"
GNSS_NAME = IGNSS + "/default"
TX_GET_EXTENSION_AGNSS_RIL = 11
TX_UPDATE_NETWORK_STATE = 4
NOT_METERED, NOT_ROAMING = 0x01, 0x02
NETWORK_HANDLE = 0
NM = "org.freedesktop.NetworkManager"
NM_PATH = "/org/freedesktop/NetworkManager"
REFRESH_S = 600


class ServiceManager(gbinder.ServiceManager):
    # add_registration_handler(name, func) stores func as an instance attribute
    # (registration_func), which the Cython base class cannot hold.
    pass


sm = ServiceManager("/dev/binder")
bus = None
last = None


def log(msg):
    print(msg, flush=True)


def network_state():
    try:
        props = dbus.Interface(bus.get_object(NM, NM_PATH), "org.freedesktop.DBus.Properties")
        state = int(props.Get(NM, "State"))
        ctype = str(props.Get(NM, "PrimaryConnectionType"))
    except dbus.exceptions.DBusException as e:
        log("NetworkManager not available: %s" % e.get_dbus_name())
        return False, 0, "none"
    connected = state >= 60                 # CONNECTED_SITE or CONNECTED_GLOBAL
    caps = NOT_ROAMING
    if ctype in ("802-11-wireless", "802-3-ethernet"):
        caps |= NOT_METERED
    return connected, caps, "%s/%d" % (ctype or "none", state)


def agnss_ril():
    remote, status = sm.get_service_sync(GNSS_NAME)
    if remote is None:
        raise RuntimeError("%s not registered (status %s)" % (GNSS_NAME, status))
    gnss = gbinder.Client(remote, IGNSS)
    reply, status = gnss.transact_sync_reply(TX_GET_EXTENSION_AGNSS_RIL, gnss.new_request())
    if reply is None:
        raise RuntimeError("getExtensionAGnssRil failed: %s" % status)
    r = reply.init_reader()
    ok, ex = r.read_int32()
    if ex != 0:
        raise RuntimeError("getExtensionAGnssRil: exception %d" % ex)
    ok, ril = r.read_nullable_object()
    if ril is None:
        raise RuntimeError("no IAGnssRil")
    return gbinder.Client(ril, IAGNSSRIL)


def push(reason, force=False):
    global last
    connected, caps, desc = network_state()
    state = (connected, caps)
    if state == last and not force:
        return
    try:
        ril = agnss_ril()
        req = ril.new_request()
        req.append_int32(1)                 # a non-null parcelable follows
        req.append_int32(28)                # its size, this field included (empty apn)
        req.append_int64(NETWORK_HANDLE)
        req.append_bool(connected)
        req.append_int32(caps)
        req.append_string16("")             # apn
        reply, status = ril.transact_sync_reply(TX_UPDATE_NETWORK_STATE, req)
        ex = reply.init_reader().read_int32()[1] if reply is not None else None
        if ex != 0:
            raise RuntimeError("status %s, exception %s" % (status, ex))
    except Exception as e:                  # HAL not up yet or restarting
        log("%s: updateNetworkState failed: %s" % (reason, e))
        last = None
        return
    last = state
    log("%s: %s -> updateNetworkState(connected=%s, capabilities=%d)" % (
        reason, desc, connected, caps))


def on_nm_changed(*args, **kwargs):
    GLib.timeout_add(500, lambda: push("network change") or False)


def on_gnss_registered(*args):
    # Called for every registration of the name, and once at once if it is already registered.
    log("%s registered" % GNSS_NAME)
    GLib.timeout_add_seconds(2, lambda: push("GNSS HAL registered", force=True) or False)


def periodic():
    push("periodic", force=True)
    return True


def main():
    global bus
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    bus.add_signal_receiver(on_nm_changed, signal_name="StateChanged",
                            dbus_interface=NM, path=NM_PATH)
    bus.add_signal_receiver(on_nm_changed, signal_name="PropertiesChanged",
                            dbus_interface="org.freedesktop.DBus.Properties", path=NM_PATH)
    push("start", force=True)
    try:
        sm.add_registration_handler(GNSS_NAME, on_gnss_registered)
    except Exception as e:
        log("no registration notifications (%s); the 10 minute refresh covers HAL restarts" % e)
    GLib.timeout_add_seconds(REFRESH_S, periodic)
    GLib.MainLoop().run()


if __name__ == "__main__":
    if sys.argv[1:] == ["--once"]:
        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        bus = dbus.SystemBus()
        push("once", force=True)
    else:
        main()
