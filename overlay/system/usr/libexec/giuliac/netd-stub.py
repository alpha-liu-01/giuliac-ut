#!/usr/bin/python3 -I
"""Minimal android.system.net.netd.INetd/default (AIDL, version 1) on /dev/binder.

Halium runs no netd. The vendor's nicmd (Qualcomm's network interface connection
manager, which DSI and so qcril's mobile data need) waits for this service before it
finishes starting; until then every data call fails with 4100 (DSI not initialised).
giuliac-ut docs/stage4-hardware.md, item 1.

Ubuntu's NetworkManager owns routing and the firewall here, so the OEM network calls
only need to succeed. Same idea as stone-ut's netd-stub.py (HIDL 1.1 on /dev/hwbinder),
for the AIDL interface this vendor uses. Every reply is a complete AIDL reply: the
exception code (0, none), then the return values.

The transaction codes and the OemNetwork layout were read from the vendor's own client,
/vendor/lib64/android.system.net.netd-V1-ndk.so (BpNetd).

Binder stability (a level each binder object carries; a client refuses an object below its own
level): vendor. Tested 2026-11-26: with "vintf", servicemanager refused the registration (the
Halium image's VINTF manifest declares only the HIDL netd); with "system", nicmd refused every
call ("Cannot do a user transaction on a system stability binder ... in a vendor stability
context"). A vendor object needs no manifest entry, and vendor clients accept it.
"""
import signal
import sys

import gbinder
from gi.repository import GLib

DEVICE = "/dev/binder"
NAME = "android.system.net.netd.INetd/default"
IFACE = "android.system.net.netd.INetd"
VERSION = 1
HASH = "df6b978ed394ebbb7970a8d4110e4b29c9b8736b"

ADD_INTERFACE_TO_OEM_NETWORK = 1        # (long, String) -> void
ADD_ROUTE_TO_OEM_NETWORK = 2            # (long, String, String, String) -> void
CREATE_OEM_NETWORK = 3                  # () -> OemNetwork {long networkHandle; int packetMark}
DESTROY_OEM_NETWORK = 4                 # (long) -> void
REMOVE_INTERFACE_FROM_OEM_NETWORK = 5   # (long, String) -> void
REMOVE_ROUTE_FROM_OEM_NETWORK = 6       # (long, String, String, String) -> void
SET_FORWARDING_BETWEEN_INTERFACES = 7   # (String, String, boolean) -> void
SET_IP_FORWARD_ENABLE = 8               # (boolean) -> void
GET_INTERFACE_HASH = 0x00fffffe
GET_INTERFACE_VERSION = 0x00ffffff

NAMES = {
    ADD_INTERFACE_TO_OEM_NETWORK: "addInterfaceToOemNetwork",
    ADD_ROUTE_TO_OEM_NETWORK: "addRouteToOemNetwork",
    CREATE_OEM_NETWORK: "createOemNetwork",
    DESTROY_OEM_NETWORK: "destroyOemNetwork",
    REMOVE_INTERFACE_FROM_OEM_NETWORK: "removeInterfaceFromOemNetwork",
    REMOVE_ROUTE_FROM_OEM_NETWORK: "removeRouteFromOemNetwork",
    SET_FORWARDING_BETWEEN_INTERFACES: "setForwardingBetweenInterfaces",
    SET_IP_FORWARD_ENABLE: "setIpForwardEnable",
    GET_INTERFACE_HASH: "getInterfaceHash",
    GET_INTERFACE_VERSION: "getInterfaceVersion",
}

EX_NONE = 0
next_net_id = 100


def log(msg):
    print(msg, flush=True)


def handler(req, code, flags):
    global next_net_id
    if code not in NAMES:
        log("unknown transaction %d" % code)
        return None, -1
    reply = obj.new_reply()
    reply.append_int32(EX_NONE)
    if code == CREATE_OEM_NETWORK:
        net_id = next_net_id
        next_net_id += 1
        handle = (net_id << 32) | 0xfacade   # what Android's netd hands out
        mark = net_id | 0x30000              # explicitlySelected|protectedFromVpn
        reply.append_int32(1)                # a parcelable follows (not null)
        reply.append_int32(4 + 8 + 4)        # its size, this field included
        reply.append_int64(handle)
        reply.append_int32(mark)
        log("createOemNetwork -> netId %d handle 0x%x mark 0x%x" % (net_id, handle, mark))
    elif code == GET_INTERFACE_VERSION:
        reply.append_int32(VERSION)
    elif code == GET_INTERFACE_HASH:
        reply.append_string16(HASH)
    else:
        log(NAMES[code])
    return reply, 0


sm = gbinder.ServiceManager(DEVICE)
obj = sm.new_local_object([IFACE], handler)
obj.set_stability(gbinder.STABILITY_VENDOR)
loop = GLib.MainLoop()


def register():
    if sm.is_present():
        st = sm.add_service_sync(NAME, obj)
        log("registered %s: %s" % (NAME, "ok" if st == 0 else st))


register()
sm.add_presence_handler(register)  # re-register if servicemanager restarts
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, loop.quit)
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, loop.quit)
loop.run()
sys.exit(0)
