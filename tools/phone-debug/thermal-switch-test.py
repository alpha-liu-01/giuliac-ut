#!/usr/bin/env python3
"""What the vendor's thermal-engine does with a cooling device already at a state when it starts
(docs/stage3-display-performance.md, item 12; UTDeck's port item P1, its follow-up on a level switch on a
hot phone). Probe rules on the skin sensor at 30 C stand in for a hot phone. As root, with the
Performance1 service not running, the service's file given as SERVICE (for its helpers):

    python3 -I thermal-switch-test.py SERVICE [engine|bridge|combine]
    python3 -I thermal-switch-test.py SERVICE parse FILE...

engine (the default):
1. Rules A: all five devices at 30 C (released below 28), sampled every second: they step down.
2. A switch to rules B with no reset: the GPU still at 30 C (a device both rule sets steer, still hot),
   the X4 at 45 C (released below 43: steered by both, now cool), the A520s and A720s not steered.
3. Level 1 back (the overlay's file) and every device reset, as the service does.
bridge: the service's own switch with its bridge, from rules A to rules C: the GPU still at 30 C, the
   X4 at 30 C with a floor of 2995.2 MHz, cpu2-4 at 45 C (cool), cpu0-1 and cpu5-6 not steered; the
   bridge checked every 0.5 s. Then level 1 back, as in engine.
combine: two rules on one device, one of them on the battery's sensor (the battery guard): the GPU with
   a skin rule at 30 C (hot) and a battery rule at 45 C (cool); the X4 with a skin rule at 45 C (cool) and
   a battery rule at 30 C (hot); the engine's active settings (thermal-engine-v2 -o) checked for the
   battery rules. Then level 1 back, as in engine.
parse: each FILE loaded into the engine in turn; its sections in the engine's active settings
   (thermal-engine-v2 -o) counted against the file's, with each rule's sensor, set and clear points.
The five devices' states (and, for bridge, their limits in MHz) are printed every 0.5 s.
"""
import importlib.util
import subprocess
import sys
import time

RULE = """[%s]
algo_type ss
sampling 1000
sensor %s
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
            floor = "device_perf_floor %d\n" % rule[3] if len(rule) > 3 and rule[3] else ""
            sensor = rule[4] if len(rule) > 4 else "skin-msm-therm"
            f.write(RULE % ("PROBE-%d" % i, sensor, dev, sp, clr, floor))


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


def sections(text):
    """The ss sections of a thermal-engine file or of its -o dump: name -> {key: value}."""
    out, cur = {}, None
    for line in text.splitlines():
        line = line.split("#")[0].strip()
        if line.startswith("["):
            cur = out.setdefault(line.strip("[]"), {})
        elif line and cur is not None:
            k, _, v = line.partition(" ")
            cur[k] = v.strip()
    return {n: r for n, r in out.items() if r.get("algo_type") == "ss"}


def main():
    spec = importlib.util.spec_from_file_location("perfservice", sys.argv[1])
    svc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(svc)
    mode = sys.argv[2] if len(sys.argv) > 2 else "engine"
    a, b, c = "/run/giuliac-probe-a.conf", "/run/giuliac-probe-b.conf", "/run/giuliac-probe-c.conf"
    d = "/run/giuliac-probe-d.conf"
    write(d, [("gpu", 30000, 28000), ("gpu", 45000, 43000, 0, "battery"),
              ("cpu-cluster3", 45000, 43000), ("cpu-cluster3", 30000, 28000, 0, "battery")])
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
        if mode == "combine":
            watch("before", 1)
            switch(d, True)
            watch("rules D: GPU skin 30 C + battery 45 C; X4 skin 45 C + battery 30 C", 8)
            out = svc.android("/vendor/bin/thermal-engine-v2", "-o").stdout
            print("-- active settings, the battery rules:")
            for name, rule in sections(out).items():
                if rule.get("sensor") == "battery":
                    print(name, rule)
        elif mode == "parse":
            for path in sys.argv[3:]:
                with open(path) as f:
                    want = sections(f.read())
                switch(path, True)
                time.sleep(1)
                got = sections(svc.android("/vendor/bin/thermal-engine-v2", "-o").stdout)
                missing = [n for n in want if n not in got]
                differ = [n for n in want if n in got and got[n] != want[n]]
                print("%s: %d sections, %d active, missing %s, differing %s" % (
                    path, len(want), len(want) - len(missing), missing or "none", differ or "none"))
                for n in want:
                    r = got.get(n, {})
                    print("  %-16s %-14s %-12s %s/%s %s" % (n, r.get("sensor"), r.get("device"),
                          r.get("set_point"), r.get("set_point_clr"), r.get("device_perf_floor", "")))
        elif mode == "bridge":
            bridge = svc.Bridge(svc.Limits())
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
