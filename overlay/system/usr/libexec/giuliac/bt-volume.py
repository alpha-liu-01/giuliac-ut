#!/usr/bin/python3 -I
"""Keep a Bluetooth audio device's own volume at its maximum when it connects.

Ubuntu Touch's volume slider sets the per-role stream volume (multimedia, alert, ...), and every
sink is meant to stay at 100%. A Bluetooth A2DP sink is different: with AVRCP absolute volume
(module-bluez5-device avrcp_absolute_volume=1) its volume is the device's own, and PulseAudio
takes it from the device when it connects. Earbuds that remember a low volume (the Moondrop
Nekocake: 40 of 127, so the sink at 31%) then play everything that much quieter underneath the
slider, until a call's HFP speaker volume happens to reset them (stone saw the same: "quiet at
first, normal after a call"). See docs/stage4-hardware.md, item 15.

So: when a bluez sink appears (and for those present at start), set it to 100%, which sends 127
to the device; the slider is then the only volume, as on the speaker. The device's own buttons
still change it while it stays connected.
"""
import re
import subprocess
import sys


def log(msg):
    print(msg, flush=True)


def bluez_sinks():
    out = subprocess.run(["pactl", "list", "sinks", "short"], capture_output=True, text=True).stdout
    sinks = {}
    for line in out.splitlines():
        f = line.split("\t")
        if len(f) > 1 and f[1].startswith("bluez_sink."):
            sinks[f[0]] = f[1]
    return sinks


def full_volume(name):
    r = subprocess.run(["pactl", "set-sink-volume", name, "100%"], capture_output=True, text=True)
    if r.returncode == 0:
        log("%s: volume 100%%" % name)
    else:
        log("%s: could not set the volume: %s" % (name, r.stderr.strip()))


def main():
    for name in bluez_sinks().values():
        full_volume(name)
    sub = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
    new_sink = re.compile(r"Event 'new' on sink #(\d+)")
    for line in sub.stdout:
        m = new_sink.search(line)
        if not m:
            continue
        name = bluez_sinks().get(m.group(1))
        if name:
            full_volume(name)
    return sub.wait()


if __name__ == "__main__":
    sys.exit(main())
