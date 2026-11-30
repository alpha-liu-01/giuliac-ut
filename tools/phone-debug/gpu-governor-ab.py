#!/usr/bin/env python3
"""The GPU governor's mod_percent in a running game, A/B (docs/stage3-display-performance.md, item 6,
UTDeck's port item P3). msm-adreno-tz scales the busy time it sees by mod_percent (100 is the vendor's);
this alternates the vendor's 100 and a test value every WINDOW seconds for ROUNDS rounds, while the
game runs untouched in one place, and prints for each window: the game's frame rate (from UTDeck's
newest .frames file, one line a second), the GPU's clock, its allowed maximum (lowered by the thermal
rules) and its busy, the X4's busy and the skin. mod_percent is put back to 100 at the end, whatever
happens. As root, with a game running through UTDeck:

    python3 -I gpu-governor-ab.py [MOD [WINDOW [ROUNDS]]]      (defaults: 200, 30 s, 3 rounds)
"""
import glob
import os
import re
import sys
import time

K = "/sys/class/kgsl/kgsl-3d0/"
MOD = K + "devfreq/mod_percent"
FRAMES = "/home/phablet/utdeck-probe/wine/games/*.frames"


def read(path):
    with open(path) as f:
        return f.read().strip()


def skin():
    for z in glob.glob("/sys/class/thermal/thermal_zone*"):
        if read(z + "/type") == "skin-msm-therm":
            return int(read(z + "/temp")) / 1000
    return float("nan")


def cpu7():
    for line in open("/proc/stat"):
        if line.startswith("cpu7 "):
            v = [int(x) for x in line.split()[1:]]
            return sum(v), v[3] + v[4]
    return 1, 0


def window(frames, mod, secs):
    with open(MOD, "w") as f:
        f.write("%d\n" % mod)
    with open(frames) as f:
        f.seek(0, os.SEEK_END)
        mhz, top, busy, temps = [], [], [], []
        t0, i0 = cpu7()
        end = time.monotonic() + secs
        while time.monotonic() < end:
            mhz.append(int(read(K + "devfreq/cur_freq")) // 1000000)
            top.append(int(read(K + "devfreq/max_freq")) // 1000000)
            busy.append(int(read(K + "gpu_busy_percentage").split()[0]))
            temps.append(skin())
            time.sleep(1)
        t1, i1 = cpu7()
        fps = [float(m.group(1)) for m in re.finditer(r", ([0-9.]+) fps,", f.read())]
    n = len(mhz)
    x4 = 100 * (1 - (i1 - i0) / max(1, t1 - t0))
    print("mod_percent %3d: %5.1f fps (%d s) | GPU %3.0f MHz, allowed %3d-%3d, busy %2.0f %% | X4 %2.0f %% busy | skin %.1f-%.1f C"
          % (mod, sum(fps) / len(fps) if fps else float("nan"), len(fps), sum(mhz) / n, min(top), max(top),
             sum(busy) / n, x4, min(temps), max(temps)), flush=True)


def main():
    mod = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    secs = float(sys.argv[2]) if len(sys.argv) > 2 else 30
    rounds = int(sys.argv[3]) if len(sys.argv) > 3 else 3
    frames = max(glob.glob(FRAMES), key=os.path.getmtime)
    print("game log", frames, flush=True)
    try:
        for _ in range(rounds):
            window(frames, 100, secs)
            window(frames, mod, secs)
    finally:
        with open(MOD, "w") as f:
            f.write("100\n")
        print("mod_percent back to", read(MOD))


if __name__ == "__main__":
    main()
