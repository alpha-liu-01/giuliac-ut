#!/usr/bin/python3 -I
"""Make usb-moded notice a USB cable that OnePlus's charger driver reports late.

usb-moded follows the "usb" power supply (oplus_mms/wired/usb). When a cable is plugged in,
that supply sends its change event while it still reads online=0 and sets online=1 a moment
later without another event: usb-moded keeps "disconnected", USB mode stays "undefined", and
adb, USB networking and developer mode are gone until a reboot (seen after using USB earphones,
which make the port a host, and before that at full charge; docs/stage4-hardware.md, items 1
and 3). The Type-C side does report the cable: the port partner appears, the role switch and
the PD supply (ucsi-source) change.

A second failure follows USB host mode (earphones, keyboards): the controller removes its gadget
device and makes a new one, but the RNDIS function's network interface stays, registered on
the old one, so /sys/class/net/rndis0 is a dangling link. usb-moded looks for the interface
there; its network modes (giuliac_dev, developer_mode) then fail ("network interface rndis0
does not exist") and it falls back to charging_only. Removing the function's configfs directory
removes that interface, and usb-moded makes the function again, with a new one.

So on those events this checks, a few times over the next 15 s:
1. rndis0 dangling and the function not in use: remove the function (usb-moded remakes it);
2. the "usb" supply online while usb-moded's mode is still "undefined": replay the supply's
   change event (udevadm trigger), so usb-moded reads it again;
3. a cable present, usb-moded in charging_only, and its saved mode something else (a fallback):
   ask for the saved mode again, once per series of checks.
It does not listen to the "usb" supply itself, so its own trigger cannot set it off again.
"""
import os
import subprocess
import sys
import threading
import time

SUPPLY = "/sys/class/power_supply/usb"
CHECKS_S = (1, 3, 6, 10, 15)
NET = "/sys/class/net/rndis0"
GADGET = "/sys/kernel/config/usb_gadget/g1"
FUNCTION = GADGET + "/functions/rndis.usb0"
MONITOR = ["udevadm", "monitor", "--kernel", "--subsystem-match=typec",
           "--subsystem-match=usb_role", "--subsystem-match=power_supply"]

wake = threading.Event()


def log(msg):
    print(msg, flush=True)


def online():
    try:
        with open(SUPPLY + "/online") as f:
            return f.read().strip() == "1"
    except OSError:
        return False


def usb_mode():
    out = subprocess.run(["/usr/sbin/usb_moded_util", "-q"], capture_output=True,
                         text=True).stdout
    for line in out.splitlines():
        if line.startswith("mode = "):
            return line[7:].strip()
    return None


def config_mode():
    out = subprocess.run(["gdbus", "call", "--system", "--dest", "com.meego.usb_moded",
                          "--object-path", "/com/meego/usb_moded",
                          "--method", "com.meego.usb_moded.get_config"],
                         capture_output=True, text=True).stdout.strip()
    return out[2:-3] if out.startswith("('") and out.endswith("',)") else None


def rndis_in_use():
    configs = GADGET + "/configs"
    try:
        return any(os.path.lexists(os.path.join(configs, c, "rndis.usb0"))
                   for c in os.listdir(configs))
    except OSError:
        return True


def repair_rndis():
    """rndis0 left on a removed gadget device: remove the function, usb-moded remakes it."""
    if not (os.path.islink(NET) and not os.path.exists(NET)):
        return False
    if not os.path.isdir(FUNCTION) or rndis_in_use():
        return False
    try:
        os.rmdir(FUNCTION)
        log("rndis0 was left on a removed gadget device: removed the RNDIS function "
            "(usb-moded makes it again)")
        return True
    except OSError as e:
        log("cannot remove %s: %s" % (FUNCTION, e))
        return False


def checker():
    while True:
        wake.wait()
        start = time.monotonic()
        wake.clear()
        replayed = requested = False
        for at in CHECKS_S:
            time.sleep(max(0, start + at - time.monotonic()))
            if wake.is_set():           # a newer event: start the checks again
                break
            repair_rndis()
            if not online():
                continue
            mode = usb_mode()
            if mode == "undefined" and not replayed:
                log("cable present (usb online=1) but usb-moded is in undefined: "
                    "replaying the supply's change event")
                subprocess.run(["udevadm", "trigger", "--action=change", SUPPLY])
                replayed = True
            elif mode == "charging_only" and not requested:
                wanted = config_mode()
                if wanted and wanted not in ("charging_only", "ask"):
                    repair_rndis()
                    log("usb-moded fell back to charging_only (saved mode %s): asking for %s "
                        "again" % (wanted, wanted))
                    subprocess.run(["/usr/sbin/usb_moded_util", "-s", wanted],
                                   capture_output=True)
                    requested = True


def main():
    threading.Thread(target=checker, daemon=True).start()
    wake.set()                          # once at start, for a cable already in
    p = subprocess.Popen(MONITOR, stdout=subprocess.PIPE, text=True)
    for line in p.stdout:
        if not line.startswith("KERNEL["):
            continue
        if "(typec)" in line or "(usb_role)" in line or "ucsi" in line:
            wake.set()
    log("udevadm monitor ended")
    return 1


if __name__ == "__main__":
    sys.exit(main())
