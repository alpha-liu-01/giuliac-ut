#!/usr/bin/python3 -I
"""Keep bluebinder (and so the Android HAL) away from the chip while its rfkill switch is blocked.

Besides bluebinder's virtual hci0 there is bt_power, from the vendor's btpower driver, and
blocking it cuts the chip's power (regulators off, BT_EN low). Android never uses that switch:
its HAL powers the chip through /dev/btpower. Flight mode (urfkill, CHANGE_ALL) blocks it.
Unblocking powers the chip on again without its firmware, behind the HAL, which still takes it
for running: the kernel's HCI Reset gets no answer, BlueZ fails to power the adapter on ("Failed
to set mode"), and the HAL kills itself ("Unable to wake SOC") and is restarted by init.
(The Bluetooth toggle no longer blocks it: /dev/rfkill is root-only, 72- and
86-giuliac-rfkill.rules, so the indicator sets BlueZ's Powered.)

So: when bt_power is blocked (or found blocked at start), bluebinder is stopped, which closes
the HAL. When it is unblocked, bluebinder is started again once the HAL service has kept the
same process for HAL_STABLE_S (a self-restart has finished): the HAL then initializes the chip
and loads its firmware (docs/stage4-hardware.md, item 2).
"""
import os
import struct
import subprocess
import sys
import time

RFKILL_TYPE_BLUETOOTH = 2
OP_DEL = 1
EVENT = struct.Struct("=IBBBB")  # idx, type, op, soft, hard (struct rfkill_event, version 1)
CHIP = "bt_power"
HAL = "vendor.bluetooth-1-1-qti"
HAL_STABLE_S = 3
HAL_WAIT_S = 30


def log(msg):
    print(msg, flush=True)


def name_of(idx):
    try:
        with open(f"/sys/class/rfkill/rfkill{idx}/name") as f:
            return f.read().strip()
    except OSError:
        return ""


def getprop(name):
    return subprocess.run(["/usr/bin/getprop", name], capture_output=True,
                          text=True).stdout.strip()


def wait_hal():
    """Until the HAL service runs with the same pid for HAL_STABLE_S (at most HAL_WAIT_S)."""
    pid, since = None, time.monotonic()
    end = since + HAL_WAIT_S
    while time.monotonic() < end:
        now = None
        if getprop(f"init.svc.{HAL}") == "running":
            now = getprop(f"init.svc_debug_pid.{HAL}")
        if now != pid:
            pid, since = now, time.monotonic()
        elif pid and time.monotonic() - since >= HAL_STABLE_S:
            return True
        time.sleep(0.5)
    return False


def main():
    fd = os.open("/dev/rfkill", os.O_RDONLY)
    chips = {}  # idx -> blocked, for the bt_power switch
    while True:
        data = os.read(fd, 64)
        if len(data) < EVENT.size:
            continue
        idx, rtype, op, soft, hard = EVENT.unpack_from(data)
        if rtype != RFKILL_TYPE_BLUETOOTH:
            continue
        if op == OP_DEL:
            chips.pop(idx, None)
            continue
        if idx not in chips and name_of(idx) != CHIP:
            continue
        blocked = bool(soft or hard)
        was = chips.get(idx)
        chips[idx] = blocked
        if was == blocked or (was is None and not blocked):
            continue
        if blocked:
            log(f"{CHIP} blocked: the chip is powered off; stopping bluebinder")
            subprocess.run(["systemctl", "stop", "--no-block", "bluebinder.service"])
        else:
            log(f"{CHIP} unblocked: waiting for the HAL, then starting bluebinder")
            if not wait_hal():
                log("the HAL did not settle; starting bluebinder anyway")
            subprocess.run(["systemctl", "start", "--no-block", "bluebinder.service"])


if __name__ == "__main__":
    sys.exit(main())
