#!/usr/bin/python3 -I
"""Bridge qcril's AIDL vendor.qti.hardware.radio.am.IQcRilAudio to PulseAudio's droid HAL.

For a voice call, qcril tells the audio HAL the call's state (for example
"vsid=...;call_state=2"): through IQcRilAudio, which the radio daemon serves once per SIM slot.
audiosystem-passthrough (type qti) forwards those strings to PulseAudio's droid module
(org.SailfishOS.AudioSystemPassthrough on PulseAudio's private D-Bus socket), which hands them
to the HAL. It only knows the HIDL vendor.qti.hardware.radio.am@1.0::IQcRilAudio on
/dev/hwbinder; this vendor serves the AIDL interface on /dev/binder (IQcRilAudio/slot1 and
slot2), so audiosystem-passthrough-qti exited at start and calls had no sound
(giuliac-ut docs/stage4-hardware.md, item 1).

The AIDL interface (read from /vendor/lib64/vendor.qti.hardware.radio.am-V1-ndk.so):
  IQcRilAudio (qcril):          1 setRequestInterface(IQcRilAudioRequest) -> IQcRilAudioResponse
                                2 setError(AudioError)
  IQcRilAudioRequest (here):    1 queryParameters(int token, String keys)
                                2 setParameters(int token, String keyValuePairs)
  IQcRilAudioResponse (qcril):  1 queryParametersResponse(int token, String values)
                                2 setParametersResponse(int token, AudioError)
AudioError is an int32 (0: ok). The request object has vendor stability, as netd-stub.py.
"""
import signal
import sys

import gbinder
from gi.repository import Gio, GLib

DEVICE = "/dev/binder"
PKG = "vendor.qti.hardware.radio.am."
AUDIO = PKG + "IQcRilAudio"
REQUEST = PKG + "IQcRilAudioRequest"
RESPONSE = PKG + "IQcRilAudioResponse"
SLOTS = ("slot1", "slot2")
VERSION = 1
HASH = "7807b67b5d557d9479da5c0f34c525bf48aaec90"

SET_REQUEST_INTERFACE = 1
QUERY_PARAMETERS = 1
SET_PARAMETERS = 2
QUERY_PARAMETERS_RESPONSE = 1
SET_PARAMETERS_RESPONSE = 2
GET_INTERFACE_HASH = 0x00fffffe
GET_INTERFACE_VERSION = 0x00ffffff
EX_NONE = 0
AUDIO_OK = 0
AUDIO_ERROR = 1

PA_PATH = "/org/sailfishos/audiosystempassthrough"
PA_IFACE = "org.SailfishOS.AudioSystemPassthrough"


def log(msg):
    print(msg, flush=True)


def value(result):
    """python-gbinder readers return (ok, value)."""
    if isinstance(result, tuple):
        return result[1] if result[0] else None
    return result


class Pulse:
    """PulseAudio's private D-Bus socket, as audiosystem-passthrough's dbus-comms.c."""

    def __init__(self):
        rt = GLib.getenv("XDG_RUNTIME_DIR") or "/run/user/32011"
        self.address = "unix:path=%s/pulse/dbus-socket" % rt
        self.conn = None

    def call(self, method, arg):
        for attempt in (1, 2):
            try:
                if self.conn is None or self.conn.is_closed():
                    self.conn = Gio.DBusConnection.new_for_address_sync(
                        self.address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT, None, None)
                r = self.conn.call_sync(None, PA_PATH, PA_IFACE, method,
                                        GLib.Variant("(s)", (arg,)), None, 0, 5000, None)
                return True, (r.unpack()[0] if r is not None and len(r.unpack()) else "")
            except GLib.Error as e:
                log("PulseAudio %s(%r) failed: %s" % (method, arg, e.message))
                self.conn = None
        return False, ""


class Slot:
    def __init__(self, sm, name, pulse):
        self.sm = sm
        self.slot = name
        self.fqname = AUDIO + "/" + name
        self.pulse = pulse
        self.local = None
        self.remote = None
        self.response = None
        self.death_id = None
        self.waiting = False
        # python-gbinder 1.3.1's add_registration_handler fails ("no attribute
        # 'registration_func'"): look again every 2 s until qcril serves the slot
        self.retry()

    def retry(self):
        if self.remote is None:
            self.connect()
        if self.remote is None and not self.waiting:
            self.waiting = True
            GLib.timeout_add_seconds(2, self.on_timer)

    def on_timer(self):
        self.waiting = False
        self.retry()
        return False

    def connect(self):
        remote, status = self.sm.get_service_sync(self.fqname)
        if remote is None:
            return
        self.local = self.sm.new_local_object([REQUEST], self.handler)
        self.local.set_stability(gbinder.STABILITY_VENDOR)
        client = gbinder.Client(remote, AUDIO)
        req = client.new_request()
        req.append_local_object(self.local)
        reply, status = client.transact_sync_reply(SET_REQUEST_INTERFACE, req)
        if reply is None or status != 0:
            log("%s: setRequestInterface failed (%s)" % (self.fqname, status))
            return
        rd = reply.init_reader()
        ex = value(rd.read_int32())
        obj = rd.read_object()
        if ex != EX_NONE or obj is None:
            log("%s: setRequestInterface returned exception %s, response %s" % (self.fqname, ex, obj))
            return
        self.remote = remote
        self.response = gbinder.Client(obj, RESPONSE)
        self.death_id = remote.add_death_handler(self.on_death)
        log("%s: connected" % self.fqname)

    def on_death(self, *args):
        log("%s: died, waiting for it to return" % self.fqname)
        self.remote = None
        self.response = None
        self.local = None
        self.retry()

    def respond(self, code, token, fill):
        if self.response is None:
            return
        req = self.response.new_request()
        req.append_int32(token)
        fill(req)
        self.response.transact_sync_oneway(code, req)

    def handler(self, req, code, flags):
        reply = self.local.new_reply()
        if code == GET_INTERFACE_VERSION:
            reply.append_int32(EX_NONE)
            reply.append_int32(VERSION)
            return reply, 0
        if code == GET_INTERFACE_HASH:
            reply.append_int32(EX_NONE)
            reply.append_string16(HASH)
            return reply, 0
        if code not in (QUERY_PARAMETERS, SET_PARAMETERS):
            log("%s: unknown transaction %d" % (self.slot, code))
            return None, -1
        rd = req.init_reader()
        token = value(rd.read_int32())
        arg = value(rd.read_string16()) or ""
        if code == SET_PARAMETERS:
            ok, _ = self.pulse.call("set_parameters", arg)
            log("%s: setParameters(%s) -> %s" % (self.slot, arg, "ok" if ok else "failed"))
            self.respond(SET_PARAMETERS_RESPONSE, token,
                         lambda r: r.append_int32(AUDIO_OK if ok else AUDIO_ERROR))
        else:
            ok, result = self.pulse.call("get_parameters", arg)
            log("%s: queryParameters(%s) -> %r" % (self.slot, arg, result))
            self.respond(QUERY_PARAMETERS_RESPONSE, token, lambda r: r.append_string16(result))
        reply.append_int32(EX_NONE)
        return reply, 0


sm = gbinder.ServiceManager(DEVICE)
pulse = Pulse()
slots = [Slot(sm, s, pulse) for s in SLOTS]
loop = GLib.MainLoop()
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, loop.quit)
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, loop.quit)
loop.run()
sys.exit(0)
