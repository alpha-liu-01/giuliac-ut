#!/usr/bin/env python3
"""What the panel is really doing (no root needed; the screen must be on).

  python3 fps-panel.py [SECONDS]      (default 20)

From stone-ut's tools/phone-debug/fps-panel.py, with the battery added (docs/stage3-display-
performance.md, item 1). Sources:
  /sys/class/drm/sde-crtc-0/vsync_event   VSYNC=<ns timestamp> (and, on this driver, a second
      line AVR_STATUS=...), updated and sysfs_notify()'d on every vsync while vsync is enabled
      (Mir keeps it enabled while the display is on). The spacing of consecutive timestamps is the
      panel's real refresh period: 8.33 ms at 120 Hz, 11.11 ms at 90 Hz, 16.67 ms at 60 Hz.
  /sys/class/drm/sde-crtc-0/measured_fps  frames actually committed to the panel in the last
      fps_periodicity_ms (1 s): the rate at which the system compositor puts new frames on
      screen.
  GPU load and clock (kgsl), CPU clock per cluster, sampled once a second.
  The battery: current_now (mA on OnePlus's driver, positive while discharging) and voltage_now
      (µV), so each line also has the power drawn. On a charger the current is the charge
      current, so the power numbers mean nothing then; the header says which.
Prints one line per second, then a summary.
"""
import os
import select
import sys
import time

CRTC = "/sys/class/drm/sde-crtc-0/"
KGSL = "/sys/class/kgsl/kgsl-3d0/"
CPUFREQ = "/sys/devices/system/cpu/cpufreq/"
BATT = "/sys/class/power_supply/battery/"


def read(path):
    with open(path) as f:
        return f.read().strip()


def battery():
    """Current in mA (positive: discharging) and power in mW, or None."""
    try:
        ma = int(read(BATT + "current_now"))
        mv = int(read(BATT + "voltage_now")) / 1000
    except (OSError, ValueError):
        return None
    return ma, ma * mv / 1000


def clocks():
    """GPU busy % and clock, CPU clock per cluster (MHz)."""
    out = []
    try:
        out.append("gpu %3s%% %3d MHz" % (read(KGSL + "gpu_busy_percentage").split()[0],
                                         int(read(KGSL + "gpuclk")) // 1000000))
    except OSError:
        pass
    pols = [p for p in os.listdir(CPUFREQ) if p.startswith("policy")]
    for pol in sorted(pols, key=lambda p: int(p.replace("policy", ""))):
        try:
            out.append("%s %4d" % (pol.replace("policy", "cpu"),
                                   int(read(CPUFREQ + pol + "/scaling_cur_freq")) // 1000))
        except OSError:
            pass
    return " ".join(out)


def vsync_ts(raw):
    """The VSYNC= timestamp (ns) from vsync_event's text, or None."""
    for line in raw.splitlines():
        if line.startswith("VSYNC="):
            try:
                return int(line.split("=", 1)[1])
            except ValueError:
                return None
    return None


def main():
    secs = int(sys.argv[1]) if len(sys.argv) > 1 else 20
    print("dpms: %s; modes: %s; battery: %s" % (
        read("/sys/class/drm/card0-DSI-1/dpms"),
        " ".join(read("/sys/class/drm/card0-DSI-1/modes").split()),
        read(BATT + "status")))
    fd = os.open(CRTC + "vsync_event", os.O_RDONLY)
    poll = select.poll()
    poll.register(fd, select.POLLPRI | select.POLLERR)
    os.read(fd, 128)
    last_ts, periods, all_periods, fps_vals, bat_vals = None, [], [], [], []
    end = time.monotonic() + secs
    next_report = time.monotonic() + 1
    while time.monotonic() < end:
        timeout = max(0, next_report - time.monotonic())
        if poll.poll(timeout * 1000):
            os.lseek(fd, 0, 0)
            ts = vsync_ts(os.read(fd, 128).decode())
            if ts and last_ts and ts > last_ts:
                periods.append((ts - last_ts) / 1e6)
            last_ts = ts or last_ts
        if time.monotonic() >= next_report:
            next_report += 1
            fps = read(CRTC + "measured_fps")
            fps_vals.append(float(fps.split()[1]))
            if periods:
                p = sorted(periods)
                vs = "vsyncs %3d median %.2f ms" % (len(p), p[len(p) // 2])
            else:
                vs = "vsyncs   0  (vsync off)"
            b = battery()
            if b:
                bat_vals.append(b)
                bs = "batt %4d mA %5.0f mW" % b
            else:
                bs = "batt ?"
            print("%s | %s | %s | %s" % (fps, vs, clocks(), bs), flush=True)
            all_periods += periods
            periods = []
    print("== summary")
    if all_periods:
        p = sorted(all_periods)
        print("vsync period median %.2f ms (%.1f Hz), %d vsync events" % (
            p[len(p) // 2], 1000 / p[len(p) // 2], len(p)))
    if fps_vals:
        print("committed frames/s: max %.1f, mean %.1f" % (max(fps_vals), sum(fps_vals) / len(fps_vals)))
    if bat_vals:
        print("battery: mean %.0f mA, %.0f mW (%s)" % (
            sum(b[0] for b in bat_vals) / len(bat_vals), sum(b[1] for b in bat_vals) / len(bat_vals),
            "valid: discharging" if read(BATT + "status") == "Discharging" else "not valid: on a charger"))


if __name__ == "__main__":
    main()
