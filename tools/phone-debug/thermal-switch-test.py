#!/usr/bin/env python3
"""What the vendor's thermal-engine does with a cooling device already at a state when it starts
(docs/stage3-display-performance.md, item 12; UTDeck's port item P1, its follow-up on a level switch on a
hot phone). Probe rules on the skin sensor at 30 C stand in for a hot phone. As root, with the
Performance1 service not running, the service's file given as SERVICE (for its helpers):

    python3 -I thermal-switch-test.py SERVICE [engine|bridge]

engine (the default):
1. Rules A: all five devices at 30 C (released below 28), sampled every second: they step down.
2. A switch to rules B with no reset: the GPU still at 30 C (a device both rule sets steer, still hot),
   the X4 at 45 C (released below 43: steered by both, now cool), the A520s and A720s not steered.
3. Level 1 back (the overlay's file) and every device reset, as the service does.
bridge: the service's own switch with its bridge, from rules A to rules C: the GPU still at 30 C, the
   X4 at 30 C with a floor of 2995.2 MHz, cpu2-4 at 45 C (cool), cpu0-1 and cpu5-6 not steered; the
   bridge checked every 0.5 s. Then level 1 back, as in engine.
The five devices' states (and, for bridge, their limits in MHz) are printed every 0.5 s.
"""
import importlib.util
import subprocess
import sys
import time

RULE = """[%s]
algo_type ss
sampling 1000
sensor skin-msm-therm
device %s
set_point %d
set_point_clr %d
time_constant 0
%s
"""
DEVICES = ("cpu-cluster0", "cpu-cluster1", "cpu-cluster2", "cpu-cluster3", "gpu")


def write(path, rules):
    with open(path, "w") as f:
        for i, rule in enumerate(rules):
            dev, sp, clr = rule[:3]
            floor = "device_perf_floor %d\n" % rule[3] if len(rule) > 3 else ""
            f.write(RULE % ("PROBE-%d" % i, dev, sp, clr, floor))


def states():
    out = {}
    import glob
    for c in glob.glob("/sys/class/thermal/cooling_device*"):
        with open(c + "/type") as f:
            t = f.read().strip()
        if t in DEVICES:
            with open(c + "/cur_state") as f:
                out[t] = int(f.read())
    return " ".join("%s %2d" % (d.replace("cpu-cluster", "c"), out[d]) for d in DEVICES)


def skin():
    import glob
    for z in glob.glob("/sys/class/thermal/thermal_zone*"):
        with open(z + "/type") as f:
            if f.read().strip() == "skin-msm-therm":
                with open(z + "/temp") as g:
                    return int(g.read()) / 1000


LIMITS = ["/sys/devices/system/cpu/cpufreq/policy%d/scaling_max_freq" % p for p in (0, 2, 5, 7)]


def limits():
    v = [int(open(f).read()) // 1000 for f in LIMITS]
    v.append(int(open("/sys/class/kgsl/kgsl-3d0/devfreq/max_freq").read()) // 1000000)
    return "| MHz " + " ".join("%4d" % x for x in v)


def watch(label, secs, bridge=None):
    t0 = time.monotonic()
    print("-- %s (skin %.1f C)" % (label, skin()), flush=True)
    while time.monotonic() - t0 < secs:
        if bridge is not None and bridge.held:
            bridge.check()
        print("%4.1f s  %s %s" % (time.monotonic() - t0, states(), limits() if bridge is not None else ""),
              flush=True)
        time.sleep(0.5)


def main():
    spec = importlib.util.spec_from_file_location("perfservice", sys.argv[1])
    svc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(svc)
    mode = sys.argv[2] if len(sys.argv) > 2 else "engine"
    a, b, c = "/run/giuliac-probe-a.conf", "/run/giuliac-probe-b.conf", "/run/giuliac-probe-c.conf"
    write(a, [(d, 30000, 28000) for d in DEVICES])
    write(b, [("gpu", 30000, 28000), ("cpu-cluster3", 45000, 43000)])
    write(c, [("gpu", 30000, 28000), ("cpu-cluster3", 30000, 28000, 2995200), ("cpu-cluster1", 45000, 43000)])

    def switch(path, reset):
        svc.android("/system/bin/setprop", "ctl.stop", svc.ENGINE_SERVICE)
        if not svc.wait_engine("stopped"):
            raise RuntimeError("thermal-engine did not stop")
        try:
            while svc.binds_on(svc.ENGINE_CONF) > 1:
                subprocess.run(["umount", svc.ENGINE_CONF], check=True)
            if path:
                subprocess.run(["mount", "--bind", path, svc.ENGINE_CONF], check=True)
            if reset:
                svc.reset_devices()
        finally:
            svc.android("/system/bin/setprop", "ctl.start", svc.ENGINE_SERVICE)
        if not svc.wait_engine("running"):
            raise RuntimeError("thermal-engine did not start")

    bridge = None
    try:
        if mode == "bridge":
            bridge = svc.Bridge()
            files = {91: a, 92: c}
            svc.level_file = lambda level: files.get(level) or svc.LEVEL1_FILE
            watch("before", 1, bridge)
            svc.set_level(91)
            watch("rules A: all five at 30 C", 8, bridge)
            svc.set_level(92, bridge)
            watch("rules C with the bridge: GPU at 30 C, X4 at 30 C floor 2995.2 MHz, cpu2-4 at 45 C, "
                  "the rest not steered; held: %s" % sorted(bridge.held), 14, bridge)
        else:
            watch("before", 1)
            switch(a, True)
            watch("rules A: all five at 30 C", 8)
            switch(b, False)
            watch("rules B, no reset: GPU at 30 C, X4 at 45 C, the rest not steered", 10)
    finally:
        switch(None, True)
        if bridge is not None:
            bridge.end_all()
        watch("level 1 back, every device reset", 3, bridge)


if __name__ == "__main__":
    main()
