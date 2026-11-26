#!/usr/bin/python3 -I
"""Restart bluebinder when its first start after a cold chip fails.

Two ways it fails, both leaving bluebinder waiting forever (polling at full CPU) until
systemd's 60 s start timeout, with BlueZ waiting behind it:

1. The kernel gives up on the HCI device. bluebinder 1.0.20 registers its virtual HCI device
   first and then asks the Android Bluetooth HAL to start the chip. The kernel at once powers the
   new device on: HCI Reset, with 2 s for the answer. From cold, the HAL takes about 2 to 3 s (it
   loads the firmware), so the Reset can time out ("Opcode 0x0c03 failed: -110"); the device
   stays down with no address. Bringing it up again (hciconfig up) is not enough: the kernel
   announces a controller to BlueZ (mgmt "Index Added") only when its first power-on succeeds.
2. The HAL fails to initialize the chip and dies ("Bluetooth binder service failed", "Remote has
   died"; the HAL's reason "Init failed_UART INIT failed"). The vendor's btpower driver powers
   the chip on by itself at boot and after an rfkill unblock, and holds its reset GPIO; the
   HAL's own power-on then cannot get the GPIO ("unable to request gpio 318 (-16)"). The HAL's
   power-off on the way out frees it, and init restarts the HAL.

In both cases a new bluebinder start works: the chip is warm, or the GPIO is free and the HAL
restarted. So this follows the current bluebinder start in the journal. After "Bluetooth binder
initialized successfully", if bluebinder is not ready within READY_WAIT_S and a virtual HCI
device is down and not initializing, bluebinder is restarted (case 1). After a HAL failure,
bluebinder is restarted once the HAL service has kept the same process for HAL_STABLE_S
(case 2). At most RETRIES restarts in a row; a successful
start clears the count (docs/stage4-hardware.md, item 2).
"""
import os
import subprocess
import sys
import threading
import time

UNIT = "bluebinder.service"
HAL_UP = "Bluetooth binder initialized successfully"
READY = "Successfully initialized vhci bluetooth"
HAL_FAILED = ("Bluetooth binder service failed", "Remote has died")
HAL = "vendor.bluetooth-1-1-qti"
HAL_STABLE_S = 3
HAL_WAIT_S = 20
READY_WAIT_S = 4
FOLLOW_S = 40
RETRIES = 3
COUNT = "/run/giuliac-bt-hci-retry.count"


def log(msg):
    print(msg, flush=True)


def prop(name):
    return subprocess.run(["systemctl", "show", "-P", name, UNIT],
                          capture_output=True, text=True).stdout.strip()


def getprop(name):
    return subprocess.run(["/usr/bin/getprop", name], capture_output=True,
                          text=True).stdout.strip()


def virtual_hci():
    """[(name, flags line)] of the virtual HCI devices, from hciconfig."""
    out = subprocess.run(["hciconfig"], capture_output=True, text=True).stdout
    devs, name, virtual = [], None, False
    for line in out.splitlines():
        if line and not line[0].isspace():
            name = line.split(":")[0]
            virtual = "Bus: Virtual" in line
        elif name and virtual and line.strip() and line.strip().split()[0] in ("UP", "DOWN"):
            devs.append((name, line.split()))
    return devs


def gave_up():
    """True when bluebinder is not ready READY_WAIT_S after the HAL came up and a virtual HCI
    device is down and not initializing. A start that works can take about 2 s from the HAL to
    ready at boot (seen 2026-11-26), with the device down and not yet initializing for part of
    that time, so the device state alone is not enough; the kernel's own wait is 2 s."""
    end = time.monotonic() + READY_WAIT_S
    while time.monotonic() < end:
        if prop("ActiveState") == "active":
            return False
        time.sleep(0.25)
    devs = virtual_hci()
    return any("UP" not in flags and "INIT" not in flags for _, flags in devs)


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


def clear():
    try:
        os.unlink(COUNT)
    except FileNotFoundError:
        pass


def restart(why):
    try:
        with open(COUNT) as f:
            n = int(f.read() or 0)
    except (OSError, ValueError):
        n = 0
    if n >= RETRIES:
        log(f"{why}; already restarted bluebinder {n} times in a row, leaving it")
        return
    with open(COUNT, "w") as f:
        f.write(str(n + 1))
    log(f"{why}: restarting bluebinder")
    # --no-block: this unit is PartOf bluebinder, and the restart stops it too
    subprocess.run(["systemctl", "restart", "--no-block", UNIT])


def main():
    inv = ""
    for _ in range(40):
        if prop("ActiveState") == "activating":
            inv = prop("InvocationID")
            if inv:
                break
        elif prop("ActiveState") == "active":
            return 0
        time.sleep(0.25)
    if not inv:
        log("bluebinder is not starting, nothing to do")
        return 0
    j = subprocess.Popen(["journalctl", "-f", "-n", "all", "-o", "cat",
                          f"_SYSTEMD_INVOCATION_ID={inv}"],
                         stdout=subprocess.PIPE, text=True)
    stop = threading.Timer(FOLLOW_S, j.terminate)
    stop.start()
    try:
        for line in j.stdout:
            if READY in line:
                clear()
                return 0
            if HAL_UP in line:
                if gave_up():
                    restart("the kernel gave up on the HCI device before the HAL was up")
                else:
                    clear()
                return 0
            if any(f in line for f in HAL_FAILED):
                log("the HAL failed to start the chip; waiting for it to restart")
                stop.cancel()
                if not wait_hal():
                    log("the HAL did not settle")
                restart("the HAL failed to start the chip")
                return 0
    finally:
        stop.cancel()
        j.terminate()
    return 0


if __name__ == "__main__":
    sys.exit(main())
