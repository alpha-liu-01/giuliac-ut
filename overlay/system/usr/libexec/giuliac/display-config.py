#!/usr/bin/python3 -I
"""The panel's refresh rate, switched live through the vendor's display config service, and the
display timing interface for games.

docs/stage3-display-performance.md, item 3 (the switch) and item 17 (frame caps). The vendor's
vendor.qti.hardware.display.config.IDisplayConfig/default (AIDL, V11; the service Qualcomm's own
framework uses) switches the panel between its modes while everything runs: setActiveConfig
takes effect at the composer's next commit, and refreshScreen makes the composer ask its client
for a frame (Mir answers that request with patch 0002 of tools/mir-android2-platform, and follows
the new rate with patch 0001; apps follow it with tools/qtubuntu's patch).

1. io.giuliac.Display1 (/io/giuliac/Display1), this phone's own, for System Settings' slider:
  property RefreshRates (au): the panel's rates, ascending (60, 90, 120 on this panel)
  property RefreshRate (u): the rate of the composer's active config
  method SetRefreshRate(u hz): the user's rate: set now (unless a game's cap holds the panel, then
    when it ends), and kept as the rate set at every boot
  signal org.freedesktop.DBus.Properties.PropertiesChanged when the rate changes
From a shell: busctl call io.giuliac.Display1 /io/giuliac/Display1 io.giuliac.Display1
SetRefreshRate u 60 (or busctl get-property ... RefreshRate).

2. io.github.alphaliu01.utdeck.DisplayTiming1 (/io/github/alphaliu01/utdeck/DisplayTiming1), the
interface UTDeck reads (UTDeck's namespace, so that any port can offer it; this is the reference
implementation, its back end Qualcomm's IDisplayConfig):
  property Version (u): 1
  property Modes (a(dt)): each refresh mode as (rate in Hz, period in ns), ascending, MEASURED on
    the panel's vsync timestamps (this panel runs 0.15 % fast of its nominal rates: 90.131 Hz)
  property RefreshPeriod (t): the active mode's period (ns)
  property VariableRefresh (b): whether the panel refreshes when a frame arrives (VRR); if so,
    property VariableRange (dd) is its lowest and highest rate and property VariableGrid (t) the
    period its refreshes snap to (0: free timing). This panel: false (its frame-driven mode stays on
    its 120 Hz grid, item 18); true only in the test mode below
  property TimingFile (s): the file below
  method RequestCap(d fps, u pid) -> (d cap, d rate, t period, u id): a game will cap its frame rate
    near fps. Without VRR the service switches the panel to the lowest mode that is a whole multiple
    of fps (within 1 %), and returns the exact cap to use (that mode's measured rate / n, for example
    45.0657 for 45), the mode's rate and period, and a request id; if no mode fits, nothing changes
    and cap = fps. With VRR, the VRR mode, cap = fps. The mode is held until process pid exits
    (pid 0: until the caller leaves the bus) or Release(id); the newest request wins, and the user's
    rate comes back after the last one
  method Release(u id)
  method GetVsync() -> (t vsync, t period, t offset): a recent vsync timestamp (CLOCK_MONOTONIC, ns),
    the period, and the offset after a vsync at which the game's limiter should hand its frames over
  The timing file /run/utdeck/display-timing (while a request holds the panel in a mode; rewritten
  about once a second and whenever the offset changes, replaced atomically; gone otherwise): lines
  period_ns=, vsync_ns=, offset_ns=. A limiter in the game's process re-reads it every 250 ms and snaps
  each deadline to vsync_ns + offset_ns + k * period_ns; on this phone that makes the frames even
  (item 17: Lomiri commits a frame a fixed time after it is handed over, so the hand-over's phase
  decides which refresh shows it). The right phase depends on the game's own present path, so the
  service finds it per request: from the frames retired to the panel, it counts the frames shown a
  refresh early or late at 8 offsets in turn (after the game's frames come at its cap), keeps the one
  whose neighbourhood is cleanest, and searches again if frames slip clearly more than found.

Test mode (item 17, "VRR-ready"): while /run/giuliac-display-vrr-test exists (root only), the
service reports VRR (30 Hz to the 120 Hz mode's rate, on the 120 Hz grid) and a request runs the
panel's frame-driven mode (config 3 with Q-Sync and a 30 Hz minimum), so UTDeck's VRR path runs for
real while the panel quantizes.

Only the vendor's own modes and Q-Sync are set, through the vendor's own service. The user's rate is
kept in /var/lib/misc/giuliac-refresh-rate, the measured periods in
/var/lib/misc/giuliac-display-periods (both on Ubuntu Touch's persistent writable list); without the
first the panel stays at the composer's start config (120 Hz on this panel).
"""
import json
import os
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
import gbinder
from gi.repository import GLib

HAL = "vendor.qti.hardware.display.config.IDisplayConfig"
PRIMARY = 1                       # DisplayType.PRIMARY
# Transaction numbers of IDisplayConfig V11, from the vendor's
# vendor.qti.hardware.display.config-V11-ndk.so (BpDisplayConfig)
TX_GET_CONFIG_COUNT = 4           # getConfigCount(DisplayType) -> int
TX_GET_ACTIVE_CONFIG = 5          # getActiveConfig(DisplayType) -> int
TX_SET_ACTIVE_CONFIG = 6          # setActiveConfig(DisplayType, int config)
TX_GET_DISPLAY_ATTRIBUTES = 7     # getDisplayAttributes(int config, DisplayType) -> Attributes
TX_REFRESH_SCREEN = 11            # refreshScreen()
TX_SET_QSYNC_MODE = 39            # setQsyncMode(int disp, QsyncMode)
QSYNC_DISPLAY = 0                 # the panel, for setQsyncMode
QSYNC_OFF = 0
QSYNC_EACH_FRAME = 3              # WAIT_FOR_COMMIT_EACH_FRAME: the connector's qsync_mode 1
QSYNC_MIN_FPS = 0x5C000000        # OnePlus's marker: the low 24 bits are the Q-Sync minimum (item 18)
VRR_CONFIG = 3                    # oplus_fhd_120, the config with OnePlus's frame-driven mode
VRR_MIN_HZ = 30                   # the panel's Q-Sync minimum (qcom,mdss-dsi-qsync-min-refresh-rate)

BUS_NAME = "io.giuliac.Display1"
OBJECT_PATH = "/io/giuliac/Display1"
INTERFACE = "io.giuliac.Display1"
T_BUS_NAME = "io.github.alphaliu01.utdeck.DisplayTiming1"
T_OBJECT_PATH = "/io/github/alphaliu01/utdeck/DisplayTiming1"
T_INTERFACE = T_BUS_NAME
STATE = "/var/lib/misc/giuliac-refresh-rate"
PERIODS = "/var/lib/misc/giuliac-display-periods"
TIMING_FILE = "/run/utdeck/display-timing"
VRR_TEST = "/run/giuliac-display-vrr-test"
VSYNC_EVENT = "/sys/class/drm/sde-crtc-0/vsync_event"
WAIT_S = 120
# The panel's periods measured on its vsync timestamps (item 17, 2026-11-27), by nominal period;
# refined while a cap is requested (and kept in PERIODS)
MEASURED_NS = {8333333: 8320900, 11111111: 11094900, 16666666: 16641800}
# From a frame's hand-over to Lomiri's commit 19.5 ms, plus the limiter's 0.4 ms wake-up and half of
# the 0.7 ms margin before the panel's TE (item 17): hand over at P / 2 minus this, modulo P
HANDOVER_TO_COMMIT_NS = 20250000
REFINE_MIN_PERIODS = 600          # vsync intervals before a measured period replaces the stored one
REFINE_ADOPT = 500e-6             # a measured period replaces the one in use only beyond 500 ppm
CAP_TOLERANCE = 0.01
# The hand-over offset is found per game (item 17: the best phase depends on the client's own
# present path, 5.5 ms apart between UTDeck's gltest on the vendor's GLES and vkcube on Turnip):
# frames retired to the panel a refresh early or late are counted for TUNE_STEPS offsets in turn
RETIRE_EVENT = "/sys/class/drm/sde-crtc-0/retire_frame_event"
TUNE_STEPS = 8
WARM_S = 1.0                      # before the first search: two windows in a row with the game's
WARM_MAX_S = 15.0                 # frames at its cap (its start-up frames are not a phase), 15 s at most
TUNE_SETTLE_S = 0.5               # limiters re-read the timing file every 250 ms
TUNE_MEASURE_S = 1.2
HOLD_WINDOW_S = 5.0
RETUNE_SLIPS = 0.03               # afterwards, a 5 s window above this, and RETUNE_WORSE above
RETUNE_WORSE = 0.05               # what the search found there, starts a new search,
RETUNE_MIN_S = 30.0               # at most every 30 s
VALID_FRAMES = 0.3                # a window counts only if its frames are within 30 % of the cap's
TUNE_RETRIES = 3                  # (before the game runs, Lomiri's own frames come at the panel's rate);
                                  # a window that does not count is measured again, up to 3 times


def log(msg):
    print(msg, flush=True)


class DisplayConfig:
    """The vendor's IDisplayConfig, through libgbinder (/dev/binder, as the container uses it)."""

    def __init__(self):
        self.sm = gbinder.ServiceManager("/dev/binder")
        self.client = None

    def connect(self, wait_s=WAIT_S):
        deadline = time.monotonic() + wait_s
        while True:
            remote, _ = self.sm.get_service_sync(HAL + "/default")
            if remote is not None:
                self.client = gbinder.Client(remote, HAL)
                return
            if time.monotonic() > deadline:
                raise RuntimeError("%s/default did not appear in %d s" % (HAL, wait_s))
            time.sleep(1)

    def call(self, code, *ints):
        """One transaction; returns the reply's reader after the AIDL exception code."""
        for attempt in (1, 2):
            if self.client is None:
                self.connect()
            req = self.client.new_request()
            for i in ints:
                req.append_int32(i)
            reply, status = self.client.transact_sync_reply(code, req)
            if reply is not None:
                self.reply = reply              # the reader points into it, and does not keep it itself
                r = reply.init_reader()
                exception = r.read_int32()[1]
                if exception != 0:
                    raise RuntimeError("transaction %d: exception %d" % (code, exception))
                return r
            # The service may have restarted with the container: connect again once
            log("transaction %d failed (status %s), reconnecting" % (code, status))
            self.client = None
        raise RuntimeError("transaction %d failed" % code)

    def config_count(self):
        return self.call(TX_GET_CONFIG_COUNT, PRIMARY).read_int32()[1]

    def active_config(self):
        return self.call(TX_GET_ACTIVE_CONFIG, PRIMARY).read_int32()[1]

    def vsync_period_ns(self, config):
        r = self.call(TX_GET_DISPLAY_ATTRIBUTES, config, PRIMARY)
        r.read_int32()                          # non-null marker
        r.read_int32()                          # parcelable size
        return r.read_int32()[1]                # Attributes.vsyncPeriod (ns)

    def set_active_config(self, config):
        self.call(TX_SET_ACTIVE_CONFIG, PRIMARY, config)

    def refresh_screen(self):
        self.call(TX_REFRESH_SCREEN)

    def set_qsync_mode(self, value):
        self.call(TX_SET_QSYNC_MODE, QSYNC_DISPLAY, value)


def read_vsync():
    """The panel's last vsync timestamp (CLOCK_MONOTONIC, ns), or None."""
    try:
        with open(VSYNC_EVENT) as f:
            for line in f:
                if line.startswith("VSYNC="):
                    return int(line[6:])
    except (OSError, ValueError):
        pass
    return None


class VsyncWatch:
    """The panel's vsync timestamps while a cap is requested: the latest one, and the period
    measured over them (the trimmed mean of intervals of one period)."""

    def __init__(self, on_period):
        self.on_period = on_period
        self.fd = None
        self.source = None
        self.last = None

    def start(self, nominal_ns, guess_ns):
        self.stop()
        self.nominal, self.guess = nominal_ns, guess_ns
        self.last = None
        self.intervals = []
        try:
            self.fd = os.open(VSYNC_EVENT, os.O_RDONLY)
        except OSError as e:
            log("vsync watch: %s" % e)
            return
        os.read(self.fd, 128)
        self.source = GLib.io_add_watch(self.fd, GLib.PRIORITY_DEFAULT,
                                        GLib.IO_PRI | GLib.IO_ERR, self._event)

    def stop(self):
        if self.source is not None:
            GLib.source_remove(self.source)
            self.source = None
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None

    def _event(self, fd, cond):
        try:
            os.lseek(fd, 0, os.SEEK_SET)
            text = os.read(fd, 128).decode()
        except OSError:
            return True
        ts = None
        for line in text.splitlines():
            if line.startswith("VSYNC="):
                try:
                    ts = int(line[6:])
                except ValueError:
                    pass
        if ts is None or (self.last is not None and ts <= self.last):
            return True
        if self.last is not None:
            # Only intervals of one period: the vsync interrupt is switched on and off with the
            # compositor's needs, and the first timestamp after it comes back can be off
            gap = ts - self.last
            if abs(gap - self.guess) <= self.guess // 200:
                self.intervals.append(gap)
                if len(self.intervals) >= REFINE_MIN_PERIODS:
                    iv = sorted(self.intervals)
                    cut = len(iv) // 10                    # the mean of the middle 80 %
                    period = round(sum(iv[cut:-cut]) / (len(iv) - 2 * cut))
                    self.intervals = []
                    if abs(period - self.nominal) <= self.nominal // 100:
                        self.guess = period
                        self.on_period(self.nominal, period)
        self.last = ts
        return True


class PhaseTuner:
    """The hand-over offset for the game holding the panel, from the frames retired to it: an offset
    is clean when the frames come the cap's whole number of refreshes apart. Searches TUNE_STEPS
    offsets over one period (the model's first), takes the one whose neighbourhood has the fewest
    frames off, then watches and searches again if frames slip clearly more than found."""

    def __init__(self, on_offset):
        self.on_offset = on_offset
        self.fd = self.src = self.timer = None
        self.offset = None

    def active(self):
        return self.timer is not None

    def start(self, period, n, cap, first):
        self.stop()
        self.period, self.n, self.cap = period, n, cap
        self.cands = [(first + i * period // TUNE_STEPS) % period for i in range(TUNE_STEPS)]
        self.last = None
        try:
            self.fd = os.open(RETIRE_EVENT, os.O_RDONLY)
            os.read(self.fd, 128)
        except OSError as e:
            log("phase: %s, the model's offset only" % e)
            self.fd = None
            return
        self.src = GLib.io_add_watch(self.fd, GLib.PRIORITY_DEFAULT, GLib.IO_PRI | GLib.IO_ERR, self._retire)
        self.timer = GLib.timeout_add(100, self._tick)
        self.last_scan = -RETUNE_MIN_S
        now = time.monotonic()
        self.state, self.warm_ok, self.warm_until = "warm", 0, now + WARM_MAX_S
        self.offset = first
        self.w_start, self.frames, self.slips = now, 0, 0

    def stop(self):
        for s in (self.src, self.timer):
            if s is not None:
                GLib.source_remove(s)
        self.src = self.timer = None
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None
        self.offset = None

    def _set(self, offset, now):
        self.offset = offset
        self.on_offset()
        self.w_start, self.frames, self.slips = now + TUNE_SETTLE_S, 0, 0

    def _scan(self, now):
        self.state, self.idx, self.rates, self.last_scan, self.retries = "scan", 0, [], now, 0
        self._set(self.cands[0], now)

    def _retire(self, fd, cond):
        try:
            os.lseek(fd, 0, os.SEEK_SET)
            line = os.read(fd, 128).decode().splitlines()[0]
            ts = int(line.split("=", 1)[1])
        except (OSError, IndexError, ValueError):
            return True
        if self.last is not None and ts > self.last and time.monotonic() >= self.w_start:
            self.frames += 1
            if round((ts - self.last) / self.period) != self.n:
                self.slips += 1
        self.last = ts
        return True

    def _rate(self, now):
        """The share of frames off in the window now ending, or None if the frames were not the game's
        at its cap (it is not running yet, or runs below its cap)."""
        expected = (now - self.w_start) * self.cap
        if expected <= 0 or abs(self.frames - expected) > VALID_FRAMES * expected:
            return None
        return self.slips / self.frames

    def _tick(self):
        now = time.monotonic()
        if self.state == "warm" and now >= self.w_start + WARM_S:
            self.warm_ok = self.warm_ok + 1 if self._rate(now) is not None else 0
            if self.warm_ok >= 2 or now >= self.warm_until:
                self._scan(now)
            else:
                self.w_start, self.frames, self.slips = now, 0, 0
        elif self.state == "scan" and now >= self.w_start + TUNE_MEASURE_S:
            rate = self._rate(now)
            if rate is None and self.retries < TUNE_RETRIES:
                self.retries += 1
                self.w_start, self.frames, self.slips = now, 0, 0
                return True
            self.rates.append(rate)
            self.retries = 0
            self.idx += 1
            if self.idx < TUNE_STEPS:
                self._set(self.cands[self.idx], now)
            else:
                self._choose(now)
        elif self.state == "hold" and now >= self.w_start + HOLD_WINDOW_S:
            rate = self._rate(now)
            if (rate is not None and rate > max(RETUNE_SLIPS, self.expected + RETUNE_WORSE)
                    and now - self.last_scan >= RETUNE_MIN_S):
                log("phase: %.1f %% of frames off at offset %d ns, searching again" % (100 * rate, self.offset))
                self.cands = [(self.offset + i * self.period // TUNE_STEPS) % self.period for i in range(TUNE_STEPS)]
                self._scan(now)
            else:
                self.w_start, self.frames, self.slips = now, 0, 0
        return True

    def _choose(self, now):
        """The offset whose neighbourhood has the fewest frames off: each offset's share smoothed
        with its neighbours' (1, 2, 1), unknown windows counted as half the frames off. With 40 to 60
        frames a window, one late frame (two intervals off) is already 3 to 5 %, so single windows are
        noisy; the smoothing also keeps away from the edge of the bad zone."""
        r = [0.5 if x is None else x for x in self.rates]
        if all(x is None for x in self.rates):
            pick = 0                                    # the game never kept its cap: the model's
        else:
            score = [r[i - 1] + 2 * r[i] + r[(i + 1) % TUNE_STEPS] for i in range(TUNE_STEPS)]
            pick = min(range(TUNE_STEPS), key=lambda i: score[i])
        self.expected = (r[pick - 1] + 2 * r[pick] + r[(pick + 1) % TUNE_STEPS]) / 4
        log("phase: offsets %s: frames off %s; chose %d ns" % (
            " ".join("%.1f" % (c / 1e6) for c in self.cands),
            " ".join("-" if x is None else "%.0f%%" % (100 * x) for x in self.rates), self.cands[pick]))
        self.state = "hold"
        self._set(self.cands[pick], now)


class Panel:
    """The panel's modes and who holds the panel: the user's rate, or the newest game request."""

    def __init__(self, hal):
        self.hal = hal
        self.nominal_of = {}                    # config -> nominal period (ns)
        for cfg in range(hal.config_count()):
            period = hal.vsync_period_ns(cfg)
            if period > 0:
                self.nominal_of[cfg] = period
        self.measured = dict(MEASURED_NS)
        try:
            with open(PERIODS) as f:
                self.measured.update({int(k): int(v) for k, v in json.load(f).items()})
        except (OSError, ValueError, AttributeError):
            pass
        self.periods_changed = False
        self.hz_of = {cfg: round(1e9 / p) for cfg, p in self.nominal_of.items()}
        self.rates = {}                         # nominal Hz -> config (the first one with that rate)
        for cfg in sorted(self.nominal_of):
            self.rates.setdefault(self.hz_of[cfg], cfg)
        self.user_hz = None
        self.requests = {}                      # id -> dict(cfg, vrr, cap, unwatch)
        self.next_id = 1
        self.qsync = False
        self.listeners = []
        self.watch = VsyncWatch(self.refined)
        self.tuner = PhaseTuner(self.write_timing)
        self.tune_key = None
        self.timer = None
        log("panel modes: %s" % ", ".join("config %d: %d Hz, %d ns (measured %d ns)" % (
            cfg, self.hz_of[cfg], p, self.period(cfg)) for cfg, p in sorted(self.nominal_of.items())))

    # The modes
    def period(self, cfg):
        nominal = self.nominal_of[cfg]
        return self.measured.get(nominal, nominal)

    def active(self):
        return self.hal.active_config()

    def current_hz(self):
        return self.hz_of.get(self.active(), 0)

    def modes(self):
        """(measured rate, period) of each nominal rate, ascending."""
        return [(1e9 / self.period(cfg), self.period(cfg)) for hz, cfg in sorted(self.rates.items())]

    def vrr_test(self):
        return os.path.exists(VRR_TEST) and VRR_CONFIG in self.nominal_of

    def offset(self, period):
        return (period // 2 - HANDOVER_TO_COMMIT_NS) % period

    def refined(self, nominal, period):
        """A new measurement, taken only when the period in use is clearly off (more than
        REFINE_ADOPT): live measurements spread by about 100 ppm and sit some 130 ppm above a
        measurement with the vsync on throughout (item 17), and with limiters re-reading the timing
        file every 250 ms that is far below what matters. So a port without a calibration (the nominal
        periods, 0.15 % off on this panel) is corrected, and a good one does not drift."""
        old = self.measured.get(nominal)
        if old is not None and abs(period - old) <= REFINE_ADOPT * old:
            return
        log("measured period %d ns for the %d ns mode (was %s)" % (period, nominal, old))
        self.measured[nominal] = period
        self.periods_changed = True

    def keep_periods(self):
        """Store the measured periods (once, when the last request ends: no writes during a game)."""
        if not self.periods_changed:
            return
        self.periods_changed = False
        log("measured periods: %s" % ", ".join("%d ns mode: %d ns" % kv for kv in sorted(self.measured.items())))
        try:
            tmp = PERIODS + ".tmp"
            with open(tmp, "w") as f:
                json.dump({str(k): v for k, v in self.measured.items()}, f)
            os.replace(tmp, PERIODS)
        except OSError as e:
            log("cannot keep the periods: %s" % e)

    # Who holds the panel
    def set_user_rate(self, hz):
        if hz not in self.rates:
            raise ValueError("%d Hz is not one of the panel's rates %s" % (hz, sorted(self.rates)))
        self.user_hz = hz
        if not self.requests:
            self.apply()

    def choose(self, fps):
        """(config, vrr, exact cap) for a requested cap."""
        if self.vrr_test():
            return VRR_CONFIG, True, fps
        best = None
        for hz, cfg in sorted(self.rates.items()):
            rate = 1e9 / self.period(cfg)
            n = round(rate / fps)
            if n >= 1 and abs(rate / n - fps) <= CAP_TOLERANCE * fps:
                best = (cfg, False, rate / n)
                break                           # the lowest rate: the most room per frame (item 17)
        return best if best else (None, False, fps)

    def request(self, fps, unwatch_setup):
        cfg, vrr, cap = self.choose(fps)
        rid = self.next_id
        self.next_id += 1
        unwatch = unwatch_setup(rid)            # may refuse (no such process) before anything is held
        self.requests[rid] = {"id": rid, "cfg": cfg, "vrr": vrr, "cap": cap, "unwatch": unwatch}
        try:
            self.apply()
        except RuntimeError:
            self.requests.pop(rid)
            unwatch()
            self.apply()
            raise
        cfg_now = self.active()
        log("request %d: cap %.4f fps (asked %.4f): config %d%s" % (
            rid, cap, fps, cfg_now, ", VRR test" if vrr else ""))
        return rid, cap, 1e9 / self.period(cfg_now), self.period(cfg_now)

    def release(self, rid, why):
        r = self.requests.pop(rid, None)
        if r is None:
            return False
        if r["unwatch"]:
            r["unwatch"]()
        log("request %d released (%s)" % (rid, why))
        self.apply()
        return True

    def target(self):
        held = [r for r in self.requests.values() if r["cfg"] is not None]
        if held:
            r = held[-1]
            return r["cfg"], r["vrr"]
        if self.user_hz is not None:
            return self.rates[self.user_hz], False
        return None, False

    def apply(self):
        cfg, vrr = self.target()
        before = self.active()
        if self.qsync and not vrr:
            self.hal.set_qsync_mode(QSYNC_MIN_FPS)      # the minimum back to 0, then Q-Sync off
            self.hal.set_qsync_mode(QSYNC_OFF)
            self.qsync = False
        if cfg is not None and cfg != before:
            self.hal.set_active_config(cfg)
            # The new mode takes effect at the composer's next commit: ask for one
            self.hal.refresh_screen()
        if vrr and not self.qsync:
            self.hal.set_qsync_mode(QSYNC_EACH_FRAME)
            self.hal.set_qsync_mode(QSYNC_MIN_FPS | VRR_MIN_HZ)
            self.qsync = True
        now = self.active()
        if cfg is not None and now != cfg:
            raise RuntimeError("asked for config %d, the composer reports config %d" % (cfg, now))
        if now != before:
            log("config %d (%d Hz), was config %d" % (now, self.hz_of.get(now, 0), before))
        # The vsync watch and the timing file only while a game holds the panel in a mode (a request
        # that no mode fits, 28 fps on this panel, gets neither: its limiter keeps its own timing)
        held = [r for r in self.requests.values() if r["cfg"] is not None]
        if held:
            if self.timer is None or now != before:
                self.watch.start(self.nominal_of[now], self.period(now))
            if self.timer is None:
                self.timer = GLib.timeout_add(1000, self.write_timing)
            if not held[-1]["vrr"]:
                r = held[-1]
                if self.tune_key != (now, r["id"]):
                    self.tune_key = (now, r["id"])
                    period = self.period(now)
                    self.tuner.start(period, max(1, round(1e9 / period / r["cap"])), r["cap"], self.offset(period))
            else:
                self.tuner.stop()
                self.tune_key = None
            self.write_timing()
        else:
            self.tuner.stop()
            self.tune_key = None
            self.watch.stop()
            self.keep_periods()
            if self.timer is not None:
                GLib.source_remove(self.timer)
                self.timer = None
            try:
                os.unlink(TIMING_FILE)
            except OSError:
                pass
        for fn in self.listeners:
            fn(before, now)

    def vsync(self):
        cfg = self.active()
        period = self.period(cfg)
        ts = self.watch.last if self.watch.source is not None and self.watch.last else read_vsync()
        offset = self.tuner.offset if self.tuner.offset is not None else self.offset(period)
        return ts or 0, period, offset

    def write_timing(self):
        ts, period, offset = self.vsync()
        if ts:
            try:
                tmp = TIMING_FILE + ".tmp"
                with open(tmp, "w") as f:
                    f.write("# %s: the panel's vsync while a frame cap is requested\n"
                            "period_ns=%d\nvsync_ns=%d\noffset_ns=%d\n" % (T_INTERFACE, period, ts, offset))
                os.chmod(tmp, 0o644)
                os.replace(tmp, TIMING_FILE)
            except OSError as e:
                log("timing file: %s" % e)
        return True


class Display(dbus.service.Object):
    """io.giuliac.Display1: the slider's interface."""

    def __init__(self, bus, panel):
        super().__init__(bus, OBJECT_PATH)
        self.panel = panel
        panel.listeners.append(self.changed)

    def changed(self, before, now):
        if self.panel.hz_of.get(before) != self.panel.hz_of.get(now):
            self.PropertiesChanged(INTERFACE, {"RefreshRate": dbus.UInt32(self.panel.hz_of.get(now, 0))}, [])

    @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
    def SetRefreshRate(self, hz):
        hz = int(hz)
        try:
            self.panel.set_user_rate(hz)
        except ValueError as e:
            raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.InvalidRate")
        except RuntimeError as e:
            raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.Failed")
        save(hz)

    def props(self):
        return {"RefreshRates": dbus.Array([dbus.UInt32(h) for h in sorted(self.panel.rates)], signature="u"),
                "RefreshRate": dbus.UInt32(self.panel.current_hz())}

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
    <method name="SetRefreshRate"><arg name="hz" type="u" direction="in"/></method>
    <property name="RefreshRates" type="au" access="read"/>
    <property name="RefreshRate" type="u" access="read"/>
  </interface>
%s</node>""" % (INTERFACE, PROPS_XML)


class Timing(dbus.service.Object):
    """io.github.alphaliu01.utdeck.DisplayTiming1: the interface for games (see the top)."""

    def __init__(self, bus, panel):
        super().__init__(bus, T_OBJECT_PATH)
        self.bus = bus
        self.panel = panel
        panel.listeners.append(self.changed)

    def changed(self, before, now):
        if before != now:
            self.PropertiesChanged(T_INTERFACE, {"RefreshPeriod": dbus.UInt64(self.panel.period(now))}, [])

    def props(self):
        p = self.panel
        vrr = p.vrr_test()
        top = 1e9 / p.period(VRR_CONFIG) if vrr else 0.0
        return {"Version": dbus.UInt32(1),
                "Modes": dbus.Array([dbus.Struct((dbus.Double(r), dbus.UInt64(t)), signature="dt")
                                     for r, t in p.modes()], signature="(dt)"),
                "RefreshPeriod": dbus.UInt64(p.period(p.active())),
                "VariableRefresh": dbus.Boolean(vrr),
                "VariableRange": dbus.Struct((dbus.Double(VRR_MIN_HZ if vrr else 0.0), dbus.Double(top)),
                                             signature="dd"),
                "VariableGrid": dbus.UInt64(p.period(VRR_CONFIG) if vrr else 0),
                "TimingFile": dbus.String(TIMING_FILE)}

    @dbus.service.method(T_INTERFACE, in_signature="du", out_signature="ddtu", sender_keyword="sender")
    def RequestCap(self, fps, pid, sender=None):
        fps, pid = float(fps), int(pid)
        if not 1.0 <= fps <= 1000.0:
            raise dbus.exceptions.DBusException("cap %g fps out of range" % fps,
                                                name=T_INTERFACE + ".Error.InvalidCap")

        def unwatch_setup(rid):
            if pid > 0:
                try:
                    pidfd = os.pidfd_open(pid)
                except OSError as e:
                    raise dbus.exceptions.DBusException("process %d: %s" % (pid, e.strerror),
                                                        name=T_INTERFACE + ".Error.InvalidProcess")
                src = GLib.io_add_watch(pidfd, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR,
                                        lambda *a: (self.panel.release(rid, "process %d ended" % pid), False)[1])

                def unwatch():
                    GLib.source_remove(src)
                    os.close(pidfd)
                return unwatch
            match = self.bus.watch_name_owner(
                sender, lambda owner: owner or self.panel.release(rid, "%s left the bus" % sender))
            return match.cancel

        try:
            rid, cap, rate, period = self.panel.request(fps, unwatch_setup)
        except RuntimeError as e:
            raise dbus.exceptions.DBusException(str(e), name=T_INTERFACE + ".Error.Failed")
        return dbus.Double(cap), dbus.Double(rate), dbus.UInt64(period), dbus.UInt32(rid)

    @dbus.service.method(T_INTERFACE, in_signature="u", out_signature="")
    def Release(self, rid):
        if not self.panel.release(int(rid), "Release"):
            raise dbus.exceptions.DBusException("no request %d" % rid, name=T_INTERFACE + ".Error.NoRequest")

    @dbus.service.method(T_INTERFACE, in_signature="", out_signature="ttt")
    def GetVsync(self):
        ts, period, offset = self.panel.vsync()
        return dbus.UInt64(ts), dbus.UInt64(period), dbus.UInt64(offset)

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        props = self.props() if interface == T_INTERFACE else {}
        if name not in props:
            raise dbus.exceptions.DBusException("no property %s.%s" % (interface, name),
                                                name="org.freedesktop.DBus.Error.UnknownProperty")
        return props[name]

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.props() if interface == T_INTERFACE else {}

    @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method(dbus.INTROSPECTABLE_IFACE, in_signature="", out_signature="s")
    def Introspect(self):
        return """<node>
  <interface name="%s">
    <method name="RequestCap"><arg name="fps" type="d" direction="in"/><arg name="pid" type="u" direction="in"/><arg name="cap" type="d" direction="out"/><arg name="rate" type="d" direction="out"/><arg name="period" type="t" direction="out"/><arg name="id" type="u" direction="out"/></method>
    <method name="Release"><arg name="id" type="u" direction="in"/></method>
    <method name="GetVsync"><arg name="vsync" type="t" direction="out"/><arg name="period" type="t" direction="out"/><arg name="offset" type="t" direction="out"/></method>
    <property name="Version" type="u" access="read"/>
    <property name="Modes" type="a(dt)" access="read"/>
    <property name="RefreshPeriod" type="t" access="read"/>
    <property name="VariableRefresh" type="b" access="read"/>
    <property name="VariableRange" type="(dd)" access="read"/>
    <property name="VariableGrid" type="t" access="read"/>
    <property name="TimingFile" type="s" access="read"/>
  </interface>
%s</node>""" % (T_INTERFACE, PROPS_XML)


PROPS_XML = """  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
    <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
    <signal name="PropertiesChanged"><arg type="s"/><arg type="a{sv}"/><arg type="as"/></signal>
  </interface>
"""


def saved():
    try:
        with open(STATE) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def save(hz):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        f.write("%d\n" % hz)
    os.replace(tmp, STATE)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    hal = DisplayConfig()
    hal.connect()
    bus = dbus.SystemBus()
    panel = Panel(hal)
    try:
        os.unlink(TIMING_FILE)
    except OSError:
        pass
    want = saved()
    if want is not None:
        try:
            panel.set_user_rate(want)
        except (ValueError, RuntimeError) as e:
            log("saved rate %d Hz not applied: %s" % (want, e))
    log("refresh rate %d Hz at start" % panel.current_hz())
    Display(bus, panel)
    Timing(bus, panel)
    # The games' name first: the unit waits for io.giuliac.Display1 (Type=dbus)
    names = [dbus.service.BusName(T_BUS_NAME, bus), dbus.service.BusName(BUS_NAME, bus)]  # noqa: F841
    GLib.MainLoop().run()


if __name__ == "__main__":
    sys.exit(main())
