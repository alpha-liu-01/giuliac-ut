#!/usr/bin/python3 -I
"""The three position alert slider: ring, vibrate, silent.

docs/stage4-hardware.md, item 8. OnePlus's tri state key driver (oplus_tri_key, hall sensors)
keeps the position in /proc/tristatekey/tri_state (1 top, 2 middle, 3 bottom) and, on every
change, presses and releases KEY_F3 on its input device "oplus,hall_tri_state_key" (the value it
passes, 1 to 3, comes out as 1: the input layer keeps only pressed or not). On Android the
framework reads the position after the key. Here this applies OnePlus's meaning of the
positions to Ubuntu Touch's sound settings (AccountsService com.lomiri.touch.AccountsService.Sound,
the settings System Settings and the sound indicator use), for every user AccountsService knows:
- bottom, ring: SilentMode false, and both vibrations in silent mode back to true (Ubuntu
  Touch's default), so that silent mode switched on from the indicator vibrates again;
- middle, vibrate: SilentMode true, IncomingCallVibrateSilentMode and
  IncomingMessageVibrateSilentMode true;
- top, silent: SilentMode true, both vibrations in silent mode false.
At start (boot), and after each KEY_F3 from the slider's input device.
"""
import os
import struct
import time

import dbus

POSITION = "/proc/tristatekey/tri_state"
INPUT_NAME = "oplus,hall_tri_state_key"
EVENT = struct.Struct("llHHi")
EV_KEY, KEY_F3 = 1, 61
SOUND = "com.lomiri.touch.AccountsService.Sound"
MODES = {
    3: ("ring", {"SilentMode": False, "IncomingCallVibrateSilentMode": True,
                 "IncomingMessageVibrateSilentMode": True}),
    2: ("vibrate", {"SilentMode": True, "IncomingCallVibrateSilentMode": True,
                    "IncomingMessageVibrateSilentMode": True}),
    1: ("silent", {"SilentMode": True, "IncomingCallVibrateSilentMode": False,
                   "IncomingMessageVibrateSilentMode": False}),
}


def log(msg):
    print(msg, flush=True)


def position():
    try:
        with open(POSITION) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def input_device():
    for name in sorted(os.listdir("/sys/class/input")):
        if not name.startswith("event"):
            continue
        try:
            with open("/sys/class/input/%s/device/name" % name) as f:
                if f.read().strip() == INPUT_NAME:
                    return "/dev/input/" + name
        except OSError:
            pass
    return None


def apply(bus, pos, why):
    if pos not in MODES:
        log("%s: position %r, nothing changed" % (why, pos))
        return
    mode, values = MODES[pos]
    try:
        accounts = dbus.Interface(bus.get_object("org.freedesktop.Accounts", "/org/freedesktop/Accounts"),
                                  "org.freedesktop.Accounts")
        users = accounts.ListCachedUsers()
    except dbus.exceptions.DBusException as e:
        log("%s: AccountsService not available: %s" % (why, e.get_dbus_name()))
        return
    for path in users:
        props = dbus.Interface(bus.get_object("org.freedesktop.Accounts", path),
                               "org.freedesktop.DBus.Properties")
        try:
            for key, value in values.items():
                if bool(props.Get(SOUND, key)) != value:
                    props.Set(SOUND, key, dbus.Boolean(value))
        except dbus.exceptions.DBusException as e:
            log("%s: %s: %s" % (why, path, e.get_dbus_name()))
            continue
    log("%s: position %d, %s" % (why, pos, mode))


def main():
    bus = dbus.SystemBus()
    for _ in range(60):                         # AccountsService may still be starting
        try:
            bus.get_object("org.freedesktop.Accounts", "/org/freedesktop/Accounts")
            break
        except dbus.exceptions.DBusException:
            time.sleep(1)
    apply(bus, position(), "start")
    dev = input_device()
    if dev is None:
        raise SystemExit("no %s input device" % INPUT_NAME)
    with open(dev, "rb", buffering=0) as f:
        while True:
            _, _, typ, code, value = EVENT.unpack(f.read(EVENT.size))
            if typ == EV_KEY and code == KEY_F3 and value == 1:
                apply(bus, position(), "slider moved")


if __name__ == "__main__":
    main()
