#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 alpha-liu-01
"""Android's vibrations in Waydroid, with a strength of their own.

Android would use the phone's vibrator HAL, which on Qualcomm phones never goes below half of the
motor's drive, whatever Android asks for: far too strong on one phone, and with no way up on another.
This daemon serves Android an AIDL android.hardware.vibrator.IVibrator/default (version 2) in
Waydroid's own service manager, where Android looks before it asks the host, and plays on the motor's
input device (force feedback: qcom-hv-haptics, qti-haptics), as Ubuntu Touch's hfd-service can.
Without this daemon, or on a phone without such a device, Android uses the host's HAL as before.

  ~/.config/ut-android-addon/vibration-strength     percent, 0 to 200; read when it changes, and
                                                    Android's last vibration comes again, to feel it
  $XDG_RUNTIME_DIR/ut-android-vibration.json        what is in use, while this runs

100 is what Android asks for. Above it nothing gets more drive than the vendor allows: what is at the
limit gets longer (a tap), or becomes a stronger effect or a plain push.

The effects are the ones the vendor's HAL plays: waveforms from its libqtivibratoreffect*.so, and the
driver's own for those that are not there. On the Ace 5 the driver's are weak stand-ins (3.6 V, all
six the same), and the library's get 7.7 V. A phone without a HEAVY_CLICK has no effects made for it:
the Nothing Phone (1)'s library has only Qualcomm's sample, one wave of 6 ms that can hardly be felt.
There each effect is a plain push, as long as the one Android plays when a phone has none.

What the drivers do (qcom-hv-haptics.c, 5.4 to 6.1):
- FF_CONSTANT: the drive, linear from zero to level 0x7fff, until it is stopped. Only the Ace 5's stops
  by itself after replay.length.
- FF_PERIODIC with FF_CUSTOM: one of the vendor's effects, its voltage scaled by the magnitude. The
  length is written back. custom_len is in bytes here, not in values as in linux/input.h; with another
  one the driver reports success and loads nothing.
- Stopping an effect (value 0) does nothing on the Ace 5's. Erasing it stops the motor on all of them,
  and closing the device erases, so also when this daemon ends.
- FF_GAIN sets the drive of a constant effect at once, up to full. Only written while one plays.
"""
import ctypes
import errno
import fcntl
import glob
import json
import os
import signal
import struct
import subprocess
import sys

import gbinder
from gi.repository import Gio, GLib

MOTORS = ("qcom-hv-haptics", "qti-haptics")
MAX = 200
# By ro.product.vendor.device: the strength until somebody sets one, and what a long vibration gets of the drive
# at 100. Found by feel: the Nothing Phone (1)'s motor needs little, half for taps and 8 % for long ones;
# the OnePlus Ace 5's taps are right as the vendor's heavy click at full strength.
PHONES = {"Spacewar": (50, 0.16), "OP5D2BL1": (200, 1.0)}
OTHERS = (100, 1.0)
TAP_MS, LONG_MS = 50, 150       # a tap; from here on a long vibration; between them, between them
STRETCH = 2.5                   # a tap at the limit gets at most so much longer
LONGEST_MS = 60000
AGAIN_MS = 600                  # of a long one, when it comes again for a new strength

DEVICE = "/dev/anbox-binder"
IVIBRATOR = "android.hardware.vibrator.IVibrator"
NAME = IVIBRATOR + "/default"
VERSION = 2
HASH = "ea8742d6993e1a82917da38b9938e537aa7fcb54"
CAPABILITIES, OFF, ON, PERFORM, EFFECTS, SET_AMPLITUDE = 1, 2, 3, 4, 5, 6
LAST = 30                       # of version 3, which Android 16 asks for; all from 7 on need what this has not
GET_INTERFACE_HASH, GET_INTERFACE_VERSION = 0x00fffffe, 0x00ffffff
CAP_AMPLITUDE_CONTROL = 4       # no callbacks: Android then counts the time itself
EX_UNSUPPORTED_OPERATION = -7

CLICK, DOUBLE_CLICK, TICK, THUD, POP, HEAVY_CLICK = range(6)
STRONGER = {TICK: HEAVY_CLICK, CLICK: HEAVY_CLICK, POP: HEAVY_CLICK, THUD: HEAVY_CLICK}
PUSHES = {CLICK: 20, TICK: 10, THUD: 30, POP: 20, HEAVY_CLICK: 30}       # ms; Android makes a DOUBLE_CLICK of two
PUSH_MS, PUSH = 20, 0.5         # where the vendor has none stronger: so long, and from this share on
FULL = 0x7fff
MAGNITUDES = (0x3fff, 0x5fff, FULL)     # EffectStrength LIGHT, MEDIUM, STRONG, as the vendor's HAL

EV_FF, FF_PERIODIC, FF_CONSTANT, FF_CUSTOM, FF_GAIN = 0x15, 0x51, 0x52, 0x5d, 0x60
EVIOCSFF, EVIOCRMFF = 0x40304580, 0x40044581
FF_HEAD = "=HhHHHHH2x"          # struct ff_effect: type, id, direction, trigger, replay (64 bit)


def log(text):
    print(text, flush=True)


LIBRARIES = "/vendor/lib64"
HAL = "vendor.qti.hardware.vibrator*.impl.so"       # one, or several since Android 14
RATES = (8000, 16000, 24000, 32000, 44100, 48000)


def read_waves(d):
    """{effect: (samples per second, samples)} from the vendor's library. It has nothing to ask by name but
    a function for Android's C library, so this looks for its table: struct effect_stream { u32 id, length,
    play_rate_hz; const int8_t *data; }, in a row by id. The Ace 5's has a second one, for Android's
    primitives, which starts with an empty NOOP; Android's effects start with a CLICK."""
    if d[:6] != b"\x7fELF\x02\x01":
        return {}
    start, = struct.unpack_from("<Q", d, 0x28)
    count, names = struct.unpack_from("<HH", d, 60)
    sections = [struct.unpack_from("<IIQQQQIIQQ", d, start + 64 * i) for i in range(count)]

    def samples(address, length):
        for _, kind, _, at, offset, size, *_ in sections:
            if kind == 1 and at and at <= address and address + length <= at + size:
                return d[offset + address - at:][:length]
        return b""
    tables = []
    for name, _, _, _, offset, size, *_ in sections:
        name = d[sections[names][4] + name:].split(b"\0")[0]
        if name not in (b".data.rel.ro", b".data"):
            continue
        at, end = offset, offset + size
        while at + 24 <= end:
            number, length, rate, zero, address = struct.unpack_from("<IIIIQ", d, at)
            wave = samples(address, length) if rate in RATES and 0 < length <= rate and not zero else b""
            if not wave:
                at += 8
                continue
            if number == 0:
                tables.append({})
            if tables and number == len(tables[-1]):
                tables[-1][number] = rate, wave
            at += 24
    return next((t for t in tables if any(t[0][1])), {})


def vendor_waves():
    """From the library that the vendor's HAL names, as there may be others for other motors"""
    try:
        hal = b""
        for path in glob.glob(LIBRARIES + "/" + HAL):
            with open(path, "rb") as f:
                hal += f.read()
        for path in sorted(glob.glob(LIBRARIES + "/libqtivibratoreffect*.so")):
            # "offload" is for phones whose always-on processor drives the motor
            if "offload" not in path and os.path.basename(path).encode() + b"\0" in hal:
                with open(path, "rb") as f:
                    return {k: w for k, w in read_waves(f.read()).items() if k in range(6)}
    except (OSError, struct.error, IndexError) as e:
        log("the vendor's waveforms: %s" % e)
    return {}


class Motor:
    """One vibration at a time on the motor's input device."""

    def __init__(self, path, waves=None):
        self.fd = os.open(path, os.O_RDWR | os.O_CLOEXEC)
        self.id = None
        self.waves = waves or {}

    def _upload(self, kind, length, body):
        effect = bytearray(struct.pack(FF_HEAD, kind, -1, 0, 0, 0, length, 0) + body.ljust(32, b"\0"))
        fcntl.ioctl(self.fd, EVIOCSFF, effect)
        self.id = struct.unpack_from("=h", effect, 2)[0]

    def _event(self, code, value):
        os.write(self.fd, struct.pack("=qqHHi", 0, 0, EV_FF, code, value))

    def _load(self, effect, magnitude):
        """The vendor's effect, ready to play; its length in ms"""
        def upload(data):
            self._upload(FF_PERIODIC, 0, struct.pack("=HHhhH4H2xIQ", FF_CUSTOM, 0, magnitude, 0, 0, 0, 0, 0, 0,
                                                     ctypes.sizeof(data), ctypes.addressof(data)))
        if effect in self.waves:
            rate, wave = self.waves[effect]
            wave = ctypes.create_string_buffer(wave, len(wave))
            # struct custom_fifo_data { u32 idx, length, play_rate_hz; u8 *data; }
            upload(ctypes.create_string_buffer(struct.pack("=III4xQ", effect, len(wave), rate, ctypes.addressof(wave)), 24))
            return -(-1000 * len(wave) // rate)
        data = (ctypes.c_int16 * 3)(effect, 0, 0)
        upload(data)
        ms = data[1] * 1000 + data[2]
        if ms <= 0:
            # Not loaded, whatever the driver says: playing it would repeat what was there before
            self.stop()
            raise OSError(errno.EINVAL, "the driver gives effect %d no length" % effect)
        return ms

    def stop(self):
        if self.id is not None:
            number, self.id = self.id, None
            fcntl.ioctl(self.fd, EVIOCRMFF, number)

    def effects(self):
        """The vendor's effects it has, and their lengths in ms. Loaded, not played."""
        found = {}
        for effect in range(6):
            try:
                found[effect] = self._load(effect, MAGNITUDES[0])
            except OSError:
                pass
            self.stop()
        return found

    def drive(self, level, ms):
        self.stop()
        # The length is for the driver that stops by itself, should this daemon not
        self._upload(FF_CONSTANT, min(ms + 50, 0xffff), struct.pack("=h", level))
        self._event(self.id, 1)

    def change(self, level):
        self._event(FF_GAIN, level)

    def play(self, effect, magnitude):
        self.stop()
        ms = self._load(effect, magnitude)
        self._event(self.id, 1)
        return ms


def find_motor():
    for path in sorted(glob.glob("/sys/class/input/event*")):
        try:
            with open(path + "/device/name") as f:
                name = f.read().strip()
            with open(path + "/device/capabilities/ff") as f:
                bits = f.read().split()
        except OSError:
            continue
        # The last word has bits 0 to 63, the one before it 64 to 127
        if name in MOTORS and len(bits) > 1 and int(bits[-2], 16) >> (FF_CONSTANT - 64) & 1:
            return name, "/dev/input/" + os.path.basename(path)
    return None, None


def phone_name():
    """The vendor's name for the phone: ro.product.device is Halium's own, halium_arm64, on some. Empty
    before Halium's Android is up."""
    def prop(name):
        try:
            return subprocess.run(["getprop", name], capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            return ""
    return prop("ro.product.vendor.device") or prop("ro.product.device") and "unknown"


class Vibrator:
    """What Android asks for, at the chosen strength."""

    def __init__(self, motor, long_share, failed, note=lambda text: None):
        self.motor, self.long_share = motor, long_share
        self.note = note        # told what Android asks for
        self.last = None        # what that was: ("on", ms, amplitude) or ("effect", effect, strength)
        self.android = False    # the running on() is Android's, not one that comes again
        self.peak = 0           # its strongest amplitude so far
        self.failed = failed    # called when the device fails in a timer
        self.strength = 0.0
        self.amplitude = 1.0
        self.timer = 0          # stops what plays
        self.start = 0          # starts what waits for its amplitude
        self.ms = 0             # of the running on(), 0 if there is none
        self.keep = False       # a tap made longer, which Android's off() does not cut
        self.playing = False
        self.effects = motor.effects()
        self.pushes = HEAVY_CLICK not in self.effects
        if self.pushes:
            self.effects = dict(PUSHES)

    def _after(self, ms, what):
        def run():
            try:
                what()
            except OSError as e:
                self.failed(e)
            return False
        return GLib.timeout_add(ms, run)

    def _clear(self):
        for timer in (self.timer, self.start):
            if timer:
                GLib.source_remove(timer)
        self.timer = self.start = 0

    def _quiet(self):
        self._clear()
        self.ms, self.keep, self.playing = 0, False, False
        self.motor.stop()

    def _ended(self):
        # Not what still waits: the second half of the preview
        waits, self.timer, self.start = self.start, 0, 0
        self._quiet()
        self.start = waits

    def _wanted(self):
        """Of the full drive; above 1 is more than there is"""
        part = min(max((self.ms - TAP_MS) / (LONG_MS - TAP_MS), 0), 1)
        return self.amplitude * self.strength * (1 + part * (self.long_share - 1))

    def off(self):
        if not self.keep:
            self._quiet()

    def on(self, ms):
        self._quiet()
        self.android, self.peak = True, 0
        if ms <= 0:
            return
        self.ms = min(ms, LONGEST_MS)
        # Android sends the amplitude right after this. Not with the last one's until then
        self.start = self._after(10, self._waited)

    def _waited(self):
        self.start = 0
        self._begin()

    def _remember(self):
        """Of several amplitudes in one on(), the strongest"""
        if self.android and self.amplitude > 0:
            self.peak = max(self.peak, self.amplitude)
            self.last = ("on", self.ms, self.peak)

    def _begin(self, at_most=LONGEST_MS):
        if self.android:
            self.note("%d ms at %d %%" % (self.ms, round(100 * self.amplitude)))
        self._remember()
        wanted, ms = self._wanted(), min(self.ms, at_most)
        level = min(int(wanted * FULL), FULL)
        if wanted > 1 and ms <= TAP_MS:
            ms, self.keep = round(ms * min(wanted, STRETCH)), True
        self.timer = self._after(ms, self._ended)
        if level > 0:
            self.motor.drive(level, ms)
            self.playing = True

    def set_amplitude(self, amplitude):
        self.amplitude = min(max(amplitude, 0.0), 1.0)
        if self.start and self.ms:
            GLib.source_remove(self.start)
            self._waited()
        elif self.ms and not self.keep:
            self._remember()
            level = min(int(self._wanted() * FULL), FULL)
            if level > 0 and self.playing:
                self.motor.change(level)
            elif level > 0:
                self.motor.drive(level, self.ms)
                self.playing = True
            elif self.playing:
                self.motor.stop()
                self.playing = False

    def perform(self, effect, strength):
        """Its length in ms, or None if there is no such effect"""
        self.note("effect %d, strength %d" % (effect, strength))
        if effect not in self.effects or not 0 <= strength < len(MAGNITUDES):
            return None
        self.last = ("effect", effect, strength)
        return self._perform(effect, strength)

    def _perform(self, effect, strength):
        self._quiet()
        if self.pushes:
            # MEDIUM, which Android asks for, is a push at full amplitude
            wanted = MAGNITUDES[strength] / MAGNITUDES[1] * self.strength
            level = min(int(wanted * FULL), FULL)
            ms = round(self.effects[effect] * min(max(wanted, 1), STRETCH))
            if level > 0:
                self.motor.drive(level, ms)
                self.timer = self._after(ms, self._ended)
            return ms
        magnitude = MAGNITUDES[strength] * self.strength
        waves = self.motor.waves
        if magnitude > FULL and STRONGER.get(effect) in waves:
            effect, magnitude = STRONGER[effect], magnitude * 0.75
        elif magnitude > FULL and effect != DOUBLE_CLICK and HEAVY_CLICK not in waves:
            self.timer = self._after(PUSH_MS, self._ended)
            self.motor.drive(min(int(PUSH * magnitude), FULL), PUSH_MS)
            return PUSH_MS
        magnitude = min(magnitude, FULL)
        if magnitude < 1:
            return 20           # nothing to feel, but Android goes on as if there were
        ms = self.motor.play(effect, int(magnitude))
        self.timer = self._after(ms + 50, self._ended)
        return ms

    def _again(self, ms, amplitude):
        self._quiet()
        self.android = False
        self.amplitude, self.ms = amplitude, ms
        self._begin(AGAIN_MS)

    def preview(self):
        """Android's last vibration again. If there was none yet, a tap and then a long one"""
        if self.last:
            kind, a, b = self.last
            self._perform(a, b) if kind == "effect" else self._again(a, b)
            return
        def long_one():
            self.start = 0
            self._again(300, 1.0)
        self._perform(CLICK, 1) if CLICK in self.effects else self._again(20, 1.0)
        self.start = self._after(500, long_one)


class Service:
    def __init__(self):
        self.vibrator = self.motor_name = None
        self.default = self.percent = 0
        self.sm = self.local = self.monitor = None
        self.registered = False
        self.used = False       # Android has asked this vibrator for something, so it is the one it uses
        self.seen = set()       # what Android has asked for since it started, for the log
        self.tries = 0
        self.failed = False
        self.loop = GLib.MainLoop()
        self.config = os.path.join(GLib.get_user_config_dir(), "ut-android-addon/vibration-strength")
        self.status_file = os.path.join(GLib.get_user_runtime_dir(), "ut-android-vibration.json")

    def run(self):
        for sig in (signal.SIGTERM, signal.SIGINT):
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, self.loop.quit)
        if self.watch():
            GLib.timeout_add_seconds(2, self.watch)
            self.loop.run()
        if self.vibrator:
            os.remove(self.status_file)
            self.guard(self.vibrator._quiet)
        return 1 if self.failed else 0

    # As waydroid-gnss-bridge.py: Waydroid's service manager comes and goes with Android, and
    # python-gbinder 1.3.1 cannot tell when, so look every 2 s
    def watch(self):
        try:
            if self.vibrator is None and not self.open():
                self.tries += 1
                if self.tries < 60:
                    return True
                log("no motor this can drive: Android uses the host's vibrator")
                self.loop.quit()
                return False
            self.look()
        except Exception as e:
            log("watch: %s" % e)
        return True

    def open(self):
        name, path = find_motor()
        phone = phone_name()
        # Not without the phone's name: it may be one whose motor needs less
        if not name or not phone or not os.access(path, os.R_OK | os.W_OK):
            return False
        self.default, long_share = PHONES.get(phone, OTHERS)
        self.motor_name = name
        os.makedirs(os.path.dirname(self.config), exist_ok=True)
        self.percent = self.read()
        self.vibrator = Vibrator(Motor(path, vendor_waves()), long_share, self.fail, self.note)
        self.vibrator.strength = self.percent / 100
        self.monitor = Gio.File.new_for_path(self.config).monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.monitor.connect("changed", lambda *_: self.changed())
        self.write_status()
        log("%s at %s, strength %d %%, %s: %s" % (
            name, path, self.percent, "pushes, as the vendor has no effects for this phone" if self.vibrator.pushes else
            "the vendor's effects" + (" and waveforms" if self.vibrator.motor.waves else ""),
            " ".join("%d (%d ms)" % e for e in self.vibrator.effects.items())))
        return True

    def read(self):
        try:
            with open(self.config) as f:
                return min(max(int(f.read(16)), 0), MAX)
        except (OSError, ValueError):
            return self.default

    def changed(self):
        percent = self.read()
        if percent == self.percent:
            return
        self.percent = percent
        self.vibrator.strength = percent / 100
        log("strength %d %%" % percent)
        self.write_status()
        self.guard(self.vibrator.preview)

    def write_status(self):
        with open(self.status_file + ".new", "w") as f:
            json.dump({"pid": os.getpid(), "motor": self.motor_name, "strength": self.percent,
                       "default": self.default, "max": MAX, "android": self.used}, f)
        os.rename(self.status_file + ".new", self.status_file)

    def look(self):
        if self.sm is None:
            if not os.access(DEVICE, os.R_OK | os.W_OK):
                return
            sm = gbinder.ServiceManager(DEVICE, "aidl6", "aidl3")
            local = sm.new_local_object([IVIBRATOR], self.handler)
            if local is None:
                return
            local.set_stability(gbinder.STABILITY_VINTF)
            self.sm, self.local = sm, local
        present = self.sm.is_present()
        if present == self.registered:
            return
        if present:
            status = self.sm.add_service_sync(NAME, self.local)
            if status != 0:
                log("registering %s failed (%s)" % (NAME, status))
                return
        self.registered, self.used = present, False
        self.seen.clear()
        log("registered %s" % NAME if present else "Waydroid's service manager is gone")
        self.write_status()
        if not present:
            self.guard(self.vibrator._quiet)

    def fail(self, e):
        """The device failing ends the daemon, which closes it; systemd starts it again"""
        log("motor: %s" % e)
        self.failed = True
        self.loop.quit()

    def guard(self, what, *args):
        try:
            return what(*args)
        except OSError as e:
            self.fail(e)

    def reply(self, *values, error=0):
        reply = self.local.new_reply()
        reply.append_int32(error & 0xffffffff)      # append_int32 is unsigned
        if error:
            reply.append_string16("not supported")
            reply.append_int32(0)
        for value in values:
            reply.append_string16(value) if isinstance(value, str) else reply.append_int32(value)
        return reply, 0

    def note(self, text):
        """One line for each kind, not for each vibration"""
        if text not in self.seen and len(self.seen) < 40:
            self.seen.add(text)
            log("Android asks for " + text)

    def handler(self, req, code, flags):
        v = self.vibrator
        if not self.used and code in range(1, LAST + 1):
            self.used = True
            log("Android uses it")
            self.write_status()
        if code == GET_INTERFACE_VERSION:
            return self.reply(VERSION)
        if code == GET_INTERFACE_HASH:
            return self.reply(HASH)
        if code == CAPABILITIES:
            return self.reply(CAP_AMPLITUDE_CONTROL)
        if code == EFFECTS:
            return self.reply(len(v.effects), *v.effects)
        if code == OFF:
            self.guard(v.off)
            return self.reply()
        reader = req.init_reader()
        if code == ON:
            ok, ms = reader.read_int32()
            if ok:
                self.guard(v.on, ms)
            return self.reply()
        if code == SET_AMPLITUDE:
            ok, amplitude = reader.read_float()
            if ok:
                self.guard(v.set_amplitude, amplitude)
            return self.reply()
        if code == PERFORM:
            (ok, effect), (ok2, strength) = reader.read_int32(), reader.read_int32()
            ms = self.guard(v.perform, effect, strength) if ok and ok2 else None
            return self.reply(error=EX_UNSUPPORTED_OPERATION) if ms is None else self.reply(ms)
        if code <= LAST:
            return self.reply(error=EX_UNSUPPORTED_OPERATION)
        log("unknown transaction %d" % code)
        return None, -1


if __name__ == "__main__":
    sys.exit(Service().run())
