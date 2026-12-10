#!/usr/bin/python3 -I
"""The "game in front" interface: the vendor's clock caps lifted, a thermal balance level and optional
clock ceilings, for as long as a game runs (UTDeck's port item P1; docs/stage3-display-performance.md,
item 12).

What Android's performance HAL does for a game and nothing did here: the vendor caps the clocks until
a hint lifts them (/proc/sys/walt/sched_fmax_cap 1804800 2707200 2707200 2147483647: the A520s at 1.8
of 2.27 GHz, both A720 clusters at 2.7 of 3.15 and 2.96 GHz; set by the vendor's
init.kernel.post_boot-pineapple_default_2_3_2_1.sh, a resource of its perf HAL). The caps are lifted
through the vendor's own HAL (vendor.qti.hardware.perf2.IPerf/default, AIDL V1), with a perf lock
holding only the cap resources of the vendor's own "Performance mode" hint (0x1091 in
/vendor/etc/perf/perfboostsconfig.xml), at its values (uncapped): the maintainer's choice, 2026-11-30;
the rest of that hint (raised minimum clocks, LLCC, a uclamp boost) is left out. The HAL puts the
vendor's values back when the lock is released.

The lock's client: the HAL runs in Android's container, which has a pid namespace of its own, and every
few seconds it drops a lock whose client process does not exist there ("Client %u does not exist,
remove lock", libqti-perfd.so). This service's own pid is not in that namespace, so a lock asked with
it was dropped after 6 to 10 s (found from UTDeck, 2026-11-30). Each lock is asked for a keeper
instead: a cat inside the container, started with lxc-attach, reading a pipe from this service. The
keeper's pid inside the container is the lock's client. When the lock is released, or this service
ends in any way (a crash, SIGKILL), the pipe closes, the keeper ends, and the HAL drops the lock by
itself at its next check.

The thermal balance levels (UTDeck's stage 6.9): every level has the same two stages on the skin
sensor (62 and 66 C, the maintainer's values since 2026-11-30, 55 and 62 C before) and the same battery
guard (every device stepped down while the battery is above 50 C), and only changes which device gives
way first:
  1 cpu-max   the GPU, the A720s and the A520s at 62 C; the X4 at 66 C, never below 2.5 GHz (the
              rules at boot, the vendor path's own file from the Halium overlay)
  2 cpu       the GPU and the A520s at 62 C; the A720s and the X4 at 66 C, down to a middle step
  3 balanced  every device at 62 C
  4 gpu       the A520s and the A720s at 62 C, the X4 too down to a middle step; the GPU at 66 C
  5 gpu-max   the X4, the A720s and the A520s at 62 C; the GPU at 66 C, never below 680 MHz
The levels' files are in /usr/share/giuliac/thermal-engine. A switch stops the vendor's
thermal-engine (Android init's service, through the container), binds the level's file over
/vendor/etc/thermal-engine.conf (the bind of level 1 stays under it), sets the five devices it steers
back to no limit (the engine does not release a device it stops controlling, item 23), and starts it.

The bridge (UTDeck's follow-up on a level switch on a hot phone, 2026-11-30): when the engine starts, it
sets every device it steers whose sensor is past the set point to no limit and steps it down again one
step a sample (5 s), whatever state the device had (tested with probe rules). On a hot phone that left
a device without its limit for up to about 75 s. So before a switch, each device the engine has
throttled is held at the clock limit in force then, through the kernel's user limit, which is separate
from the engine's (scaling_max_freq of the cluster's cpufreq policy; the GPU's devfreq max_freq), and the
kernel applies the lower of the two, never below the floor of the new level's hot rules for the
device. A device's bridge ends once the engine has stepped it back to the state it had (or further),
once every sensor that steers it is below the clear point of the new level's rule (or the new level has
no rule for it), or at the latest after the time the engine needs to step back that far ((state + 2)
samples). Only values already in force are written, all from the vendor's tables.

The clock ceilings (UTDeck's 6.9, 2026-11-30): a hold may carry a ceiling per device, a maximum clock
set through the same user limits for as long as the hold is the newest. The kernel applies the lower of
a ceiling and the engine's limit, so the thermal rules stay underneath. A ceiling is always an entry of
the device's own table (a request is rounded down to one; below the lowest, the lowest) and never above
its top: it only lowers a clock. Each user limit is the lower of its device's ceiling and bridge, or
the top of its table when it has neither. Devices by their cpufreq policy (policy0 the A520s, policy2
cpu2-4, policy5 cpu5-6, policy7 the X4) and gpu; clocks in kHz for every device.

GPU memory in the background (UTDeck's port item P19, 2026-12-07): the GPU driver (KGSL, the vendor's
msm_kgsl.ko, kgsl_reclaim.c) keeps a state per process in /sys/class/kgsl/kgsl/proc/PID/state, root's
only. A process in "background" may have its GPU memory pushed out to swap (zram here) by the driver;
"foreground" (every process's state at its start) brings it back in at once. The driver reclaims only
from kswapd, when memory is short, and only the memory a process allocated through KGSL itself and
not cached (buffers it imports, such as window buffers shared with Xwayland, never go); a process
that submits GPU work, or touches a reclaimed buffer with the CPU, gets its memory back first. So
"background" is safe for any process: at worst it is slower to resume. This service sets it for a
caller's own processes while a game runs and puts "foreground" back afterwards. Never for a process of
another user, Lomiri's (its unit, Xwayland :0 included), the on-screen keyboard's, a held game's or
the given game's (or one of their children).
The driver's own trigger is kswapd, which reaches it only under heavy memory pressure (seen at about
1.9 GB available of 11 GB). The port's kernel adds /proc/sys/vm/shrink_module (kernel/patches/0010):
writing a module's name runs that module's shrinkers once, as kswapd would. So after GpuBackground the
service writes msm_kgsl there, which makes the driver push out the background processes' memory at
once, within its own limits (the vendor's max_reclaim_limit, 200 MB a process, and
page_reclaim_per_call, 150 MB a request), and asks again while the amount pushed out still grows (at
most RECLAIM_ROUNDS times). Without that file (another kernel) the memory goes only when memory is
short.

On the system bus as io.github.alphaliu01.utdeck.Performance1 (/io/github/alphaliu01/utdeck/Performance1),
in UTDeck's namespace so that any port can offer it:
  property Version (u): 3 (2 had no GpuBackground, 1 no ceilings)
  property Levels (a(us)): each level as (number, name), as above
  property Level (u): the level in force now (1 without a game)
  property Boosting (b): whether the caps are lifted now
  property Tables (a(sau)): each device's clocks, kHz, lowest first
  property Ceilings (a(su)): the ceilings in force now (empty without one)
  method Hold(u level, u pid) -> (u id): a game comes to the front, with its level (0: the port's
    default, 1). The caps are lifted and the level set until process pid exits (pid 0: until the
    caller leaves the bus) or Release(id); the newest hold's level wins, and after the last one the
    caps and level 1 come back
  method HoldProfile(u level, a(su) ceilings, u pid) -> (u id, a(su) set): Hold with ceilings, each
    (device, kHz; 0 for none); returns the ceilings as set. The newest hold's ceilings win, as its
    level does (a Hold has none)
  method Release(u id)
  method GpuBackground(au pids, u pid) -> (u id, au set): each of pids (the caller's own processes
    that have GPU memory) in KGSL's "background" state until process pid exits (pid 0: until the
    caller leaves the bus) or GpuForeground(id); returns the processes set (the others are refused,
    each with a line in the journal; an error if none is left). A process named in two calls stays
    in the background until both end
  method GpuForeground(u id): those processes back in "foreground"
  signal org.freedesktop.DBus.Properties.PropertiesChanged when Level, Boosting or Ceilings changes
Started by D-Bus on the first call (giuliac-performance.service); it ends 5 minutes after the last
hold and the last GpuBackground, once no bridge is left. Its state is in /run/giuliac-performance.json,
so that a restart (or ExecStopPost, with --reset, after a crash) releases a lock, a level, user limits
and processes in the background it left behind.
From a shell: busctl call io.github.alphaliu01.utdeck.Performance1 /io/github/alphaliu01/utdeck/Performance1
io.github.alphaliu01.utdeck.Performance1 Hold uu 1 0 (held while busctl runs: use a pid instead).
"""
import json
import os
import subprocess
import sys
import time

BUS_NAME = "io.github.alphaliu01.utdeck.Performance1"
OBJECT_PATH = "/io/github/alphaliu01/utdeck/Performance1"
INTERFACE = BUS_NAME
IDLE_S = 300
STATE = "/run/giuliac-performance.json"

PERF_NAME = "vendor.qti.hardware.perf2.IPerf/default"
PERF_IFACE = "vendor.qti.hardware.perf2.IPerf"
PERF_LOCK_ACQUIRE, PERF_LOCK_RELEASE = 11, 13   # transaction codes (BpPerf, V1)
# The cap resources of the vendor's Performance mode (0x1091), at its values: MPCTLV3_SCHED_FMAX_CAP
# for the BIG, LITTLE, PRIME and TITANIUM clusters, and MPCTLV3_SCHED_MAX_FREQ_PARTIAL_HALT.
CAP_RESOURCES = [0x43C1C000, 0x7FFFFFFF, 0x43C1C100, 0x7FFFFFFF, 0x43C1C200, 0x7FFFFFFF,
                 0x43C1C300, 0x7FFFFFFF, 0x43C20000, 0x7FFFFFFF]

LEVELS = [(1, "cpu-max"), (2, "cpu"), (3, "balanced"), (4, "gpu"), (5, "gpu-max")]
LEVEL_DIR = "/usr/share/giuliac/thermal-engine"
ENGINE_CONF = "/android/vendor/etc/thermal-engine.conf"
ENGINE_SERVICE = "thermal-engine"
ENGINE_DEVICES = ("cpu-cluster0", "cpu-cluster1", "cpu-cluster2", "cpu-cluster3", "gpu")
LEVEL1_FILE = "/usr/share/halium-overlay/vendor/etc/thermal-engine.conf"   # bound at boot
# each engine device: its name in the interface, its user limit file and that file's unit (in kHz)
CPUFREQ = "/sys/devices/system/cpu/cpufreq/policy%d/"
GPU_DEVFREQ = "/sys/class/kgsl/kgsl-3d0/devfreq/"
DEVICES = {"cpu-cluster0": ("policy0", CPUFREQ % 0 + "scaling_max_freq", 1),
           "cpu-cluster1": ("policy2", CPUFREQ % 2 + "scaling_max_freq", 1),
           "cpu-cluster2": ("policy5", CPUFREQ % 5 + "scaling_max_freq", 1),
           "cpu-cluster3": ("policy7", CPUFREQ % 7 + "scaling_max_freq", 1),
           "gpu": ("gpu", GPU_DEVFREQ + "max_freq", 1000)}
BY_NAME = {v[0]: k for k, v in DEVICES.items()}
BRIDGE_CHECK_S = 1
# --elevated-privileges=LSM: the container is unconfined and has no seccomp profile, so this changes
# nothing for the processes started in it. Without it LXC 5.0.3 asks the container for its profile
# under the old key "lxc.seccomp" too, which the container logs as an error at every attach, three
# for each hold (docs/stage5-release.md, "Boot errors").
ANDROID = ["lxc-attach", "-n", "android", "--elevated-privileges=LSM", "--"]
KGSL_PROC = "/sys/class/kgsl/kgsl/proc/%d/"
SHRINK_MODULE = "/proc/sys/vm/shrink_module"   # the port's kernel (kernel/patches/0010)
KGSL_MODULE = "msm_kgsl"
RECLAIM_ROUNDS, RECLAIM_WAIT_MS = 8, 1000
# the session's own units, never put in the background: Lomiri (its Xwayland :0 runs in its unit) and
# the on-screen keyboard, which draws over a game; apps run in scopes, never in these
SESSION_UNITS = ("maliit-server.service",)


def log(msg):
    print(msg, flush=True)


def level_file(level):
    if level == 1:
        return LEVEL1_FILE
    name = dict(LEVELS)[level]
    return "%s/level%d-%s.conf" % (LEVEL_DIR, level, name)


def read_text(path):
    with open(path) as f:
        return f.read().strip()


def write_text(path, value):
    with open(path, "w") as f:
        f.write("%s\n" % value)


def rules_of(path):
    """The rules of a thermal-engine file, per device a list of (sensor, set point, clear point
    (m°C), floor (the device's unit, 0 for none), sampling (ms)). Of two rules on one device, the
    stricter one wins (tested 2026-11-30)."""
    rules, cur = {}, {}

    def end():
        if "device" in cur and "set_point_clr" in cur:
            rules.setdefault(cur["device"], []).append(
                (cur.get("sensor", ""), int(cur.get("set_point", 0)), int(cur["set_point_clr"]),
                 int(cur.get("device_perf_floor", 0)), int(cur.get("sampling", 5000))))
    with open(path) as f:
        for line in f:
            line = line.split("#")[0].strip()
            if line.startswith("["):
                end()
                cur = {}
            elif line:
                k, _, v = line.partition(" ")
                cur[k] = v.strip()
    end()
    return rules


def sensor_temp(name):
    """A thermal zone's temperature by its type, in m°C (None if there is none)."""
    for d in os.listdir("/sys/class/thermal"):
        if d.startswith("thermal_zone"):
            try:
                if read_text("/sys/class/thermal/%s/type" % d) == name:
                    return int(read_text("/sys/class/thermal/%s/temp" % d))
            except (OSError, ValueError):
                pass
    return None


def cooling_devices():
    """The engine's devices: name -> cooling device directory."""
    out = {}
    for d in sorted(os.listdir("/sys/class/thermal")):
        if d.startswith("cooling_device"):
            base = "/sys/class/thermal/" + d
            try:
                kind = read_text(base + "/type")
            except OSError:
                continue
            if kind in ENGINE_DEVICES:
                out[kind] = base
    return out


def table(dev):
    """A device's clocks in kHz, lowest first (a CPU's boost clocks are listed apart)."""
    if dev == "gpu":
        return sorted(int(v) // 1000 for v in read_text(GPU_DEVFREQ + "available_frequencies").split())
    base = os.path.dirname(DEVICES[dev][1]) + "/"
    values = set(int(v) for v in read_text(base + "scaling_available_frequencies").split())
    try:
        values |= set(int(v) for v in read_text(base + "scaling_boost_frequencies").split())
    except OSError:
        pass
    return sorted(values)


def round_down(dev, khz):
    """The table entry at or below khz (below the lowest: the lowest)."""
    t = table(dev)
    below = [v for v in t if v <= khz]
    return below[-1] if below else t[0]


class Limits:
    """The kernel's user limits of the five devices: each the lower of its ceiling (the newest
    hold's profile) and its bridge, or the top of its table with neither (see the top)."""

    def __init__(self):
        self.ceiling = {}   # device -> kHz
        self.bridge = {}    # device -> kHz

    def touched(self):
        return sorted(set(self.ceiling) | set(self.bridge))

    def effective(self, dev):
        """The limit in force now (the engine's included), in kHz."""
        return int(read_text(DEVICES[dev][1])) // DEVICES[dev][2]

    def write(self, dev):
        want = [v for v in (self.ceiling.get(dev), self.bridge.get(dev)) if v]
        khz = min(want) if want else table(dev)[-1]
        try:
            write_text(DEVICES[dev][1], khz * DEVICES[dev][2])
        except OSError as e:
            log("user limit of %s not set to %d kHz: %s" % (dev, khz, e))

    def set_ceilings(self, ceilings):
        """ceilings: device -> kHz (already table entries); the others have none."""
        before = dict(self.ceiling)
        self.ceiling = dict(ceilings)
        for dev in set(before) | set(ceilings):
            if before.get(dev) != ceilings.get(dev):
                self.write(dev)

    def end_all(self):
        devs = self.touched()
        self.ceiling.clear()
        self.bridge.clear()
        for dev in devs:
            self.write(dev)


def end_user_limits(devices):
    """Put the user limit of these devices back to the top of their tables (after a crash)."""
    for dev in devices:
        try:
            write_text(DEVICES[dev][1], table(dev)[-1] * DEVICES[dev][2])
        except (OSError, KeyError, ValueError) as e:
            log("user limit of %s not put back: %s" % (dev, e))


class Bridge:
    """Throttled devices held at their limit across a level switch (see the top)."""

    def __init__(self, limits):
        self.limits = limits
        self.held = {}      # device -> the engine's state it had at the switch
        self.since = {}     # device -> when the switch was (monotonic s)
        self.rules = {}

    def begin(self, rules):
        """Before the engine stops: hold every throttled device at the limit in force (rules: the new
        level's)."""
        self.rules = rules
        for dev, base in cooling_devices().items():
            try:
                state = max(int(read_text(base + "/cur_state")), self.held.get(dev, 0))
                if state <= 0:
                    continue
                khz = self.limits.effective(dev)
                # not below the floor of the rules that will throttle it (a rule without one: none)
                hot = [r for r in rules.get(dev, []) if (sensor_temp(r[0]) or 0) >= r[2]]
                if hot:
                    khz = max(khz, min(r[3] for r in hot) // DEVICES[dev][2])
                self.limits.bridge[dev] = khz
                self.limits.write(dev)
                self.since[dev] = time.monotonic()
                if dev not in self.held:
                    log("bridge: %s held at %d kHz (state %d)" % (dev, khz, state))
                self.held[dev] = state
            except (OSError, ValueError) as e:
                log("bridge: %s not held: %s" % (dev, e))

    def check(self):
        """End the bridges the engine has caught up with or the new rules release; True while any
        is left."""
        cooling = cooling_devices()
        for dev, state in list(self.held.items()):
            why = None
            rules = self.rules.get(dev, [])
            try:
                engine = int(read_text(cooling[dev] + "/cur_state"))
            except (OSError, KeyError, ValueError):
                engine = None
            if not rules:
                why = "no rule for it at this level"
            elif engine is not None and engine >= state:
                why = "the engine at state %d" % engine
            elif time.monotonic() - self.since[dev] > (state + 2) * max(r[4] for r in rules) / 1000:
                why = "%d samples, the engine at state %s" % (state + 2, engine)
            elif all((sensor_temp(r[0]) if sensor_temp(r[0]) is not None else -1) < r[2] for r in rules):
                why = "every sensor below its clear point"
            if why:
                del self.held[dev], self.since[dev], self.limits.bridge[dev]
                self.limits.write(dev)
                log("bridge: %s ended (%s)" % (dev, why))
        return bool(self.held)

    def end_all(self):
        for dev in list(self.held):
            self.limits.bridge.pop(dev, None)
            self.limits.write(dev)
        self.held.clear()
        self.since.clear()


class PerfHal:
    """The vendor's perf HAL, through libgbinder (as the display service reaches its HAL)."""

    def __init__(self):
        import gbinder
        sm = gbinder.ServiceManager("/dev/binder")
        remote, status = sm.get_service_sync(PERF_NAME)
        if remote is None:
            raise RuntimeError("%s not found (status %d)" % (PERF_NAME, status))
        self.client = gbinder.Client(remote, PERF_IFACE)
        self.sm, self.remote = sm, remote

    def _reserved(self, req, client):
        # what the vendor's own client (libqti-perfd-client.so) sends: the caller's tid and pid; here
        # the keeper's pid inside Android's container for both (see the top)
        req.append_int32(2)
        req.append_int32(client)
        req.append_int32(client)

    def _call(self, code, fill, want_int):
        req = self.client.new_request()
        fill(req)
        reply, status = self.client.transact_sync_reply(code, req)
        if status != 0 or reply is None:
            raise RuntimeError("perf HAL transaction %d failed (status %d)" % (code, status))
        r = reply.init_reader()
        ok, exc = r.read_int32()
        if not ok or exc != 0:
            raise RuntimeError("perf HAL transaction %d: exception %s" % (code, exc))
        if want_int:
            ok, value = r.read_int32()
            if not ok:
                raise RuntimeError("perf HAL transaction %d: no result" % code)
            return value
        return None

    def lift_caps(self, client):
        """perfLockAcquire(handle 0, duration 0 (until released), the cap resources) -> handle, held
        while process client (a pid inside Android's container) lives."""
        def fill(req):
            req.append_int32(0)
            req.append_int32(0)
            req.append_int32(len(CAP_RESOURCES))
            for v in CAP_RESOURCES:
                req.append_int32(v)
            self._reserved(req, client)
        handle = self._call(PERF_LOCK_ACQUIRE, fill, True)
        if handle <= 0:
            raise RuntimeError("perf lock refused (%d)" % handle)
        return handle

    def release(self, handle, client):
        def fill(req):
            req.append_int32(handle)
            self._reserved(req, client)
        self._call(PERF_LOCK_RELEASE, fill, False)


def android(*args):
    return subprocess.run(ANDROID + list(args), capture_output=True, text=True, timeout=10)


class Keeper:
    """A process inside Android's container that stands for one perf lock (see the top): its shell
    prints its pid there, then becomes cat on a pipe from this service, so it ends with the pipe."""

    def __init__(self):
        self.proc = subprocess.Popen(ANDROID + ["/system/bin/sh", "-c", "echo $$; exec /system/bin/cat"],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL)
        line = self.proc.stdout.readline()
        try:
            self.pid = int(line)
        except ValueError:
            self.stop()
            raise RuntimeError("no keeper in Android's container (%r)" % line)

    def stop(self):
        self.proc.stdin.close()
        try:
            self.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        self.proc.stdout.close()


def engine_state():
    return android("/system/bin/getprop", "init.svc." + ENGINE_SERVICE).stdout.strip()


def wait_engine(want, seconds=10):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if engine_state() == want:
            return True
        time.sleep(0.2)
    return False


def binds_on(path):
    """How many mounts sit on path (1: the Halium overlay's level 1 only)."""
    n = 0
    with open("/proc/self/mountinfo") as f:
        for line in f:
            if line.split()[4] == path:
                n += 1
    return n


def reset_devices():
    done = []
    for kind, base in cooling_devices().items():
        try:
            write_text(base + "/cur_state", 0)
            done.append(kind)
        except OSError as e:
            log("cooling device %s: %s" % (kind, e))
    return done


def set_level(level, bridge=None):
    """Load the level's rules into the vendor's thermal-engine (see the top); with a bridge, the
    throttled devices are held across the switch, and the bridge's check() ends each hold."""
    if bridge is not None:
        bridge.begin(rules_of(level_file(level)))
    android("/system/bin/setprop", "ctl.stop", ENGINE_SERVICE)
    if not wait_engine("stopped"):
        log("thermal-engine did not stop; level %d not set" % level)
        android("/system/bin/setprop", "ctl.start", ENGINE_SERVICE)
        raise RuntimeError("thermal-engine did not stop")
    try:
        while binds_on(ENGINE_CONF) > 1:
            subprocess.run(["umount", ENGINE_CONF], check=True)
        if level != 1:
            subprocess.run(["mount", "--bind", level_file(level), ENGINE_CONF], check=True)
        reset_devices()
    finally:
        android("/system/bin/setprop", "ctl.start", ENGINE_SERVICE)
    if not wait_engine("running"):
        raise RuntimeError("thermal-engine did not start again")


def proc_start(pid):
    """A process's start time (clock ticks after boot), so that a pid used again is not taken for it;
    None once it has ended."""
    try:
        with open("/proc/%d/stat" % pid) as f:
            return int(f.read().rsplit(")", 1)[1].split()[19])
    except (OSError, IndexError, ValueError):
        return None


def proc_status(pid, key):
    with open("/proc/%d/status" % pid) as f:
        for line in f:
            if line.startswith(key + ":"):
                return line.split()[1:]
    return []


def proc_unit(pid):
    """The last part of a process's cgroup (its systemd unit or scope)."""
    with open("/proc/%d/cgroup" % pid) as f:
        for line in f:
            if line.startswith("0::"):
                return line.strip().rsplit("/", 1)[-1]
    return ""


def proc_ancestors(pid):
    """pid and its parents up to init."""
    out = []
    while pid > 1 and pid not in out:
        out.append(pid)
        try:
            pid = int(proc_status(pid, "PPid")[0])
        except (OSError, IndexError, ValueError):
            break
    return out


def gpu_state(pid):
    return read_text(KGSL_PROC % pid + "state")


def set_gpu_state(pid, start, state):
    """Write KGSL's state of a process, if it is still the process started at start."""
    if proc_start(pid) != start:
        return False
    try:
        write_text(KGSL_PROC % pid + "state", state)
    except OSError as e:
        log("GPU state of process %d not set to %s: %s" % (pid, state, e))
        return False
    return True


def gpu_mem_mb(pid):
    """A process's GPU memory now: (allocated by KGSL, of which pushed out, imported), in MB."""
    def mb(name):
        try:
            return int(read_text(KGSL_PROC % pid + name)) / 1048576
        except (OSError, ValueError):
            return 0.0
    return (mb("gpumem_mapped") + mb("gpumem_unmapped"), mb("gpumem_reclaimed"), mb("imported_mem"))


def foreground_all(procs):
    """Put back "foreground" for processes left in the background (pid -> start time)."""
    for pid, start in procs.items():
        if set_gpu_state(int(pid), start, "foreground"):
            log("process %s back in the GPU's foreground" % pid)


def save(state):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, STATE)


def reset(hal_factory=PerfHal):
    """Put back what a previous run left: its perf lock and its level."""
    try:
        with open(STATE) as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    if state.get("handle"):
        try:
            # its keeper ended with it, so the HAL drops the lock by itself too; this is sooner
            hal_factory().release(int(state["handle"]), int(state.get("client", 1)))
            log("released the perf lock %d left by a previous run" % state["handle"])
        except Exception as e:  # the HAL may have restarted, which drops its locks anyway
            log("perf lock %s not released: %s" % (state["handle"], e))
    if state.get("level", 1) != 1 or binds_on(ENGINE_CONF) > 1:
        set_level(1)
        log("thermal level 1 put back after a previous run")
    if state.get("limited"):
        end_user_limits(state["limited"])
        log("user limits put back after a previous run: %s" % " ".join(state["limited"]))
    if state.get("background"):
        foreground_all(state["background"])
    try:
        os.unlink(STATE)
    except OSError:
        pass


def main_service():
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib

    class Performance(dbus.service.Object):
        def __init__(self, bus, loop):
            super().__init__(bus, OBJECT_PATH)
            self.bus, self.loop = bus, loop
            self.hal = None
            self.handle = 0
            self.keeper = None
            self.limits = Limits()
            self.bridge = Bridge(self.limits)
            self.bridge_timer = None
            self.level = 1
            self.holds = {}          # id -> (level, ceilings, unwatch, pid)
            self.order = []          # ids, oldest first
            self.next_id = 1
            self.backs = {}          # GpuBackground id -> ({pid: start time}, unwatch)
            self.back_refs = {}      # (pid, start time) -> how many GpuBackground ids name it
            self.idle = None
            self.rearm()

        def rearm(self):
            if self.idle is not None:
                GLib.source_remove(self.idle)
                self.idle = None
            if not self.holds and not self.backs:
                self.idle = GLib.timeout_add_seconds(IDLE_S, self.idle_end)

        def watch(self, pid, sender, end):
            """Call end(why) once process pid exits (pid 0: once sender leaves the bus); returns the
            function that stops watching."""
            if pid > 0:
                try:
                    pidfd = os.pidfd_open(pid)
                except OSError as e:
                    raise dbus.exceptions.DBusException("process %d: %s" % (pid, e.strerror),
                                                        name=INTERFACE + ".Error.InvalidProcess")
                src = GLib.io_add_watch(pidfd, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR,
                                        lambda *a: (end("process %d ended" % pid), False)[1])

                def unwatch():
                    GLib.source_remove(src)
                    os.close(pidfd)
                return unwatch
            match = self.bus.watch_name_owner(sender, lambda owner: owner or end("%s left the bus" % sender))
            return match.cancel

        def idle_end(self):
            if self.bridge.held:
                return True     # once the bridges are over
            self.loop.quit()
            return False

        def save_state(self):
            save({"handle": self.handle, "client": self.keeper.pid if self.keeper else 0,
                  "level": self.level, "limited": self.limits.touched(),
                  "background": {str(p): s for p, s in self.back_refs}})

        def check_bridge(self):
            left = self.bridge.check()
            self.save_state()
            if not left:
                self.bridge_timer = None
            return left

        def ceilings_prop(self):
            return dbus.Array([dbus.Struct((dbus.String(DEVICES[d][0]), dbus.UInt32(v)), signature="su")
                               for d, v in sorted(self.limits.ceiling.items())], signature="(su)")

        def props(self):
            return {"Version": dbus.UInt32(3),
                    "Levels": dbus.Array([dbus.Struct((dbus.UInt32(n), dbus.String(s)), signature="us")
                                          for n, s in LEVELS], signature="(us)"),
                    "Level": dbus.UInt32(self.level),
                    "Boosting": dbus.Boolean(self.handle > 0),
                    "Tables": dbus.Array([dbus.Struct((dbus.String(DEVICES[d][0]),
                                                       dbus.Array([dbus.UInt32(v) for v in table(d)],
                                                                  signature="u")), signature="sau")
                                          for d in ENGINE_DEVICES], signature="(sau)"),
                    "Ceilings": self.ceilings_prop()}

        def apply(self):
            """Make the caps, the ceilings and the level match the holds."""
            before = (self.level, self.handle > 0, dict(self.limits.ceiling))
            want = self.holds[self.order[-1]][0] if self.order else 1
            # the ceilings before a level switch, so that a bridge holds what is in force with them
            self.limits.set_ceilings(self.holds[self.order[-1]][1] if self.order else {})
            if self.order and not self.handle:
                if self.hal is None:
                    self.hal = PerfHal()
                keeper = Keeper()
                try:
                    self.handle = self.hal.lift_caps(keeper.pid)
                except Exception:
                    keeper.stop()
                    raise
                self.keeper = keeper
                log("caps lifted (perf lock %d, client %d in Android's container)" % (self.handle, keeper.pid))
            if want != self.level:
                try:
                    set_level(want, self.bridge)
                finally:
                    if self.bridge.held and self.bridge_timer is None:
                        self.bridge_timer = GLib.timeout_add_seconds(BRIDGE_CHECK_S, self.check_bridge)
                log("thermal level %d (%s)" % (want, dict(LEVELS)[want]))
                self.level = want
            if not self.order and self.handle:
                try:
                    self.hal.release(self.handle, self.keeper.pid)
                    log("caps back (perf lock %d released)" % self.handle)
                finally:
                    self.handle = 0
                    self.keeper.stop()
                    self.keeper = None
            self.save_state()
            now = (self.level, self.handle > 0, dict(self.limits.ceiling))
            if now != before:
                self.PropertiesChanged(INTERFACE, {"Level": dbus.UInt32(self.level),
                                                   "Boosting": dbus.Boolean(self.handle > 0),
                                                   "Ceilings": self.ceilings_prop()}, [])

        def release_hold(self, hid, why):
            entry = self.holds.pop(hid, None)
            if entry is None:
                return False
            self.order.remove(hid)
            entry[2]()
            log("hold %d ended: %s" % (hid, why))
            try:
                self.apply()
            except Exception as e:
                log("after hold %d: %s" % (hid, e))
            self.rearm()
            return True

        @dbus.service.method(INTERFACE, in_signature="uu", out_signature="u", sender_keyword="sender")
        def Hold(self, level, pid, sender=None):
            return dbus.UInt32(self.hold(level, {}, pid, sender))

        @dbus.service.method(INTERFACE, in_signature="ua(su)u", out_signature="ua(su)", sender_keyword="sender")
        def HoldProfile(self, level, ceilings, pid, sender=None):
            want = {}
            for name, khz in ceilings:
                dev = BY_NAME.get(str(name))
                if dev is None:
                    raise dbus.exceptions.DBusException(
                        "no device %s (%s)" % (name, ", ".join(DEVICES[d][0] for d in ENGINE_DEVICES)),
                        name=INTERFACE + ".Error.InvalidDevice")
                if int(khz):
                    want[dev] = round_down(dev, int(khz))
            hid = self.hold(level, want, pid, sender)
            return (dbus.UInt32(hid),
                    dbus.Array([dbus.Struct((dbus.String(DEVICES[d][0]), dbus.UInt32(v)), signature="su")
                                for d, v in sorted(want.items())], signature="(su)"))

        def hold(self, level, ceilings, pid, sender):
            level, pid = int(level) or 1, int(pid)
            if level not in dict(LEVELS):
                raise dbus.exceptions.DBusException("no level %d (1 to %d)" % (level, len(LEVELS)),
                                                    name=INTERFACE + ".Error.InvalidLevel")
            hid = self.next_id
            unwatch = self.watch(pid, sender, lambda why: self.release_hold(hid, why))
            self.next_id += 1
            self.holds[hid] = (level, ceilings, unwatch, pid)
            self.order.append(hid)
            log("hold %d: level %d%s for %s" % (
                hid, level, "".join(", %s %d kHz" % (DEVICES[d][0], v) for d, v in sorted(ceilings.items())),
                "process %d" % pid if pid > 0 else sender))
            try:
                self.apply()
            except Exception as e:
                self.holds.pop(hid)
                self.order.remove(hid)
                unwatch()
                try:
                    self.apply()
                except Exception as e2:
                    log("after a failed hold: %s" % e2)
                raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.Failed")
            self.rearm()
            return hid

        @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
        def Release(self, hid):
            if not self.release_hold(int(hid), "Release"):
                raise dbus.exceptions.DBusException("no hold %d" % hid, name=INTERFACE + ".Error.NoHold")

        def refusal(self, p, uid, games):
            """Why process p may not go to the GPU's background (None: it may)."""
            if p <= 1:
                return "not a process"
            try:
                if uid != 0 and any(int(u) != uid for u in proc_status(p, "Uid")):
                    return "not the caller's"
                if not os.path.isdir(KGSL_PROC % p):
                    return "no GPU memory"
                unit = proc_unit(p)
                if (unit.startswith("lomiri") and unit.endswith(".service")) or unit in SESSION_UNITS:
                    return "the session's own (%s)" % unit
                if games & set(proc_ancestors(p)):
                    return "a game's"
            except OSError:
                return "no such process"
            return None

        @dbus.service.method(INTERFACE, in_signature="auu", out_signature="uau", sender_keyword="sender")
        def GpuBackground(self, pids, pid, sender=None):
            pid = int(pid)
            uid = int(self.bus.get_unix_user(sender))
            games = {h[3] for h in self.holds.values() if h[3] > 0} | ({pid} if pid > 0 else set())
            procs, refused = {}, []
            for p in dict.fromkeys(int(v) for v in pids):
                start = proc_start(p) if p > 0 else None
                why = "no such process" if start is None else self.refusal(p, uid, games)
                if why is None and proc_start(p) != start:
                    why = "no such process"
                if why:
                    refused.append("%d %s" % (p, why))
                else:
                    procs[p] = start
            if refused:
                log("GPU background: refused process %s" % ", ".join(refused))
            if not procs:
                raise dbus.exceptions.DBusException(
                    "no process to put in the background (%s)" % ", ".join(refused),
                    name=INTERFACE + ".Error.InvalidProcess")
            bid = self.next_id
            unwatch = self.watch(pid, sender, lambda why: self.end_background(bid, why))
            self.next_id += 1
            done = {}
            for p, start in procs.items():
                key = (p, start)
                if key in self.back_refs or set_gpu_state(p, start, "background"):
                    self.back_refs[key] = self.back_refs.get(key, 0) + 1
                    done[p] = start
                    mem, out, imported = gpu_mem_mb(p)
                    log("process %d (%s) in the GPU's background: %.1f MB, %.1f MB of it pushed out, "
                        "%.1f MB imported" % (p, read_text("/proc/%d/comm" % p), mem, out, imported))
            if not done:
                unwatch()
                raise dbus.exceptions.DBusException("no process put in the background (see the journal)",
                                                    name=INTERFACE + ".Error.Failed")
            self.backs[bid] = (done, unwatch)
            self.start_reclaim(bid)
            log("GPU background %d: %s until %s" % (bid, " ".join(str(p) for p in done),
                                                    "process %d ends" % pid if pid > 0 else sender + " leaves"))
            self.save_state()
            self.rearm()
            return (dbus.UInt32(bid), dbus.Array([dbus.UInt32(p) for p in done], signature="u"))

        def start_reclaim(self, bid):
            """Ask the driver to push out the background processes' memory now (see the top)."""
            if not os.path.exists(SHRINK_MODULE):
                log("GPU background %d: no %s in this kernel; the driver pushes the memory out only "
                    "when memory is short" % (bid, SHRINK_MODULE))
                return
            rounds = {"asked": 0, "last": -1.0}

            def step():
                entry = self.backs.get(bid)
                if entry is None:
                    return False
                pushed = {p: gpu_mem_mb(p)[1] for p in entry[0]}
                total = sum(pushed.values())
                if rounds["asked"] and (total <= rounds["last"] + 0.05 or rounds["asked"] >= RECLAIM_ROUNDS):
                    log("GPU background %d: %.1f MB pushed out after %d requests (%s)" % (
                        bid, total, rounds["asked"],
                        ", ".join("%d %.1f MB of %.1f" % (p, v, gpu_mem_mb(p)[0]) for p, v in pushed.items())))
                    return False
                rounds["last"] = total
                try:
                    write_text(SHRINK_MODULE, KGSL_MODULE)
                except OSError as e:
                    log("GPU background %d: reclaim not asked: %s" % (bid, e))
                    return False
                rounds["asked"] += 1
                return True

            if step():
                GLib.timeout_add(RECLAIM_WAIT_MS, step)

        def end_background(self, bid, why):
            entry = self.backs.pop(bid, None)
            if entry is None:
                return False
            procs, unwatch = entry
            unwatch()
            for p, start in procs.items():
                key = (p, start)
                self.back_refs[key] -= 1
                if self.back_refs[key] > 0:
                    continue
                del self.back_refs[key]
                if set_gpu_state(p, start, "foreground"):
                    mem, out, _ = gpu_mem_mb(p)
                    log("process %d back in the GPU's foreground: %.1f MB, %.1f MB of it pushed out when "
                        "asked back" % (p, mem, out))
            log("GPU background %d ended: %s" % (bid, why))
            self.save_state()
            self.rearm()
            return True

        @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
        def GpuForeground(self, bid):
            if not self.end_background(int(bid), "GpuForeground"):
                raise dbus.exceptions.DBusException("no GpuBackground %d" % bid,
                                                    name=INTERFACE + ".Error.NoHold")

        @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
        def Get(self, interface, name):
            props = self.props() if interface == INTERFACE else {}
            if name not in props:
                raise dbus.exceptions.DBusException("no property %s.%s" % (interface, name),
                                                    name="org.freedesktop.DBus.Error.UnknownProperty")
            return props[name]

        @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
        def GetAll(self, interface):
            return self.props() if interface == INTERFACE else {}

        @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
        def PropertiesChanged(self, interface, changed, invalidated):
            pass

        @dbus.service.method(dbus.INTROSPECTABLE_IFACE, in_signature="", out_signature="s")
        def Introspect(self):
            return """<node>
  <interface name="%s">
    <method name="Hold"><arg name="level" type="u" direction="in"/><arg name="pid" type="u" direction="in"/><arg name="id" type="u" direction="out"/></method>
    <method name="HoldProfile"><arg name="level" type="u" direction="in"/><arg name="ceilings" type="a(su)" direction="in"/><arg name="pid" type="u" direction="in"/><arg name="id" type="u" direction="out"/><arg name="set" type="a(su)" direction="out"/></method>
    <method name="Release"><arg name="id" type="u" direction="in"/></method>
    <method name="GpuBackground"><arg name="pids" type="au" direction="in"/><arg name="pid" type="u" direction="in"/><arg name="id" type="u" direction="out"/><arg name="set" type="au" direction="out"/></method>
    <method name="GpuForeground"><arg name="id" type="u" direction="in"/></method>
    <property name="Version" type="u" access="read"/>
    <property name="Levels" type="a(us)" access="read"/>
    <property name="Level" type="u" access="read"/>
    <property name="Boosting" type="b" access="read"/>
    <property name="Tables" type="a(sau)" access="read"/>
    <property name="Ceilings" type="a(su)" access="read"/>
  </interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
    <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
    <signal name="PropertiesChanged"><arg type="s"/><arg type="a{sv}"/><arg type="as"/></signal>
  </interface>
</node>""" % INTERFACE

    reset()
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    loop = GLib.MainLoop()
    service = Performance(bus, loop)
    name = dbus.service.BusName(BUS_NAME, bus)  # noqa: F841 (held for the service's lifetime)
    loop.run()
    # the idle timeout ends the loop only without holds or bridges, so the caps and level 1 are back
    if service.handle or service.level != 1:
        service.order.clear()
        service.holds.clear()
        service.apply()
    service.bridge.end_all()
    service.limits.end_all()
    foreground_all({p: s for p, s in service.back_refs})
    try:
        os.unlink(STATE)
    except OSError:
        pass


def main():
    if sys.argv[1:] == ["--reset"]:
        reset()
        return 0
    main_service()
    return 0


if __name__ == "__main__":
    sys.exit(main())
