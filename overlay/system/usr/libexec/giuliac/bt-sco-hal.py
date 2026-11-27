#!/usr/bin/python3 -I
"""Tell the audio HAL about Bluetooth hands-free headsets, as Android's audio framework does.

Call audio to a Bluetooth headset runs DSP -> SLIMbus -> Bluetooth chip -> SCO link, so the HAL
routes it (PulseAudio's droid sink on port output-bluetooth_sco, chosen by telephony-service at
call start). The HAL refuses that route unless it was told three things that Android's audio
policy and Bluetooth stack send and nothing sends here (docs/stage4-hardware.md, item 3):
- connect=<AUDIO_DEVICE_OUT_BLUETOOTH_SCO> and connect=<AUDIO_DEVICE_IN_BLUETOOTH_SCO_HEADSET>
  ("SCO output and input devices are all unavailable");
- A2dpSuspended=true ("Cannot route stream to SCO if A2dp is not suspended"); it only suspends
  the HAL's own A2DP offload, which is not used here (media goes through BlueZ and PulseAudio),
  so it is set for as long as a headset is connected, ahead of any call;
- bt_wbs=off, after connect: the SCO device at 8 kHz, for CVSD links (PulseAudio's bluez module
  runs with enable_msbc=false, and hci_vhci's legacy_sco setup cannot carry mSBC).
This follows PulseAudio's cards: while a bluez card offers a hands-free profile, the HAL has the
SCO devices; when none does, they are disconnected again (only after a connect sent here: the
HAL's connection count has no floor). The HAL is reached through PulseAudio's private D-Bus
socket, as qcrilam-bridge.py does.
"""
import json
import subprocess
import sys
import time

from gi.repository import Gio, GLib

OUT_SCO = 0x10            # AUDIO_DEVICE_OUT_BLUETOOTH_SCO
IN_SCO = 0x80000008       # AUDIO_DEVICE_IN_BLUETOOTH_SCO_HEADSET
HFP_PROFILES = ("handsfree_head_unit", "headset_head_unit")
PA_PATH = "/org/sailfishos/audiosystempassthrough"
PA_IFACE = "org.SailfishOS.AudioSystemPassthrough"


def log(msg):
    print(msg, flush=True)


def set_parameters(arg):
    rt = GLib.getenv("XDG_RUNTIME_DIR") or "/run/user/32011"
    try:
        c = Gio.DBusConnection.new_for_address_sync(
            "unix:path=%s/pulse/dbus-socket" % rt,
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT, None, None)
        c.call_sync(None, PA_PATH, PA_IFACE, "set_parameters", GLib.Variant("(s)", (arg,)),
                    None, 0, 5000, None)
        c.close_sync(None)
        return True
    except GLib.Error as e:
        log("set_parameters(%s) failed: %s" % (arg, e.message))
        return False


def headsets():
    """Names of the bluez cards that offer an available hands-free profile."""
    out = subprocess.run(["pactl", "-f", "json", "list", "cards"],
                         capture_output=True, text=True).stdout
    try:
        cards = json.loads(out or "[]")
    except ValueError:
        return None
    found = []
    for c in cards:
        if not c.get("name", "").startswith("bluez_card."):
            continue
        profiles = c.get("profiles", {})
        if any(p in profiles and profiles[p].get("available") for p in HFP_PROFILES):
            found.append(c["name"])
    return found


def apply(present):
    # bt_wbs only takes once the SCO devices are connected: sent before, a fresh HAL drops it and
    # connect sets them to its 16 kHz default, over an 8 kHz link (the first call after boot
    # sounded muffled). And the HAL counts connects and disconnects without a floor: a disconnect
    # with nothing connected leaves its count at -1, so the next connect only brings it to 0 and
    # the devices stay unavailable. So disconnect only follows a connect sent here (main()).
    if present:
        params = ["connect=%d" % OUT_SCO, "connect=%d" % IN_SCO, "bt_wbs=off",
                  "A2dpSuspended=true"]
    else:
        params = ["A2dpSuspended=false", "disconnect=%d" % OUT_SCO, "disconnect=%d" % IN_SCO]
    return all([set_parameters(p) for p in params])


def main():
    state = False   # the HAL starts with no SCO device connected
    p = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
    line = "start"
    while True:
        if line == "start" or "on card" in line or "on server" in line:
            found = headsets()
            if found is not None and bool(found) != state:
                if apply(bool(found)):
                    log("Bluetooth hands-free %s: SCO devices %s in the HAL" %
                        (", ".join(found) if found else "none",
                         "connected" if found else "disconnected"))
                    state = bool(found)
                else:
                    time.sleep(1)
        line = p.stdout.readline()
        if not line:
            log("pactl subscribe ended")
            return 1


if __name__ == "__main__":
    sys.exit(main())
