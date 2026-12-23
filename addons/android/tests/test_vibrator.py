#!/usr/bin/python3 -B
"""waydroid-vibrator-bridge.py with a motor, a clock and a Waydroid that are made up. The motor does
what qcom-hv-haptics does on the Ace 5, the strictest of them: it stops only when its effect is erased,
and refuses a second one before. Needs no phone, and nothing vibrates."""
import ctypes, errno, importlib.util, json, os, struct, subprocess, sys, tempfile, types, unittest

BRIDGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../vibration/waydroid-vibrator-bridge.py")


class Clock:
    """GLib's timers"""
    def __init__(self):
        self.now, self.timers, self.last = 0, {}, 0

    def timeout_add(self, ms, fn):
        self.last += 1
        self.timers[self.last] = (self.now + ms, ms, fn)
        return self.last

    def timeout_add_seconds(self, s, fn):
        return self.timeout_add(1000 * s, fn)

    def source_remove(self, n):
        del self.timers[n]          # GLib complains about one that is gone; this fails

    def run(self, ms):
        end = self.now + ms
        while True:
            due = sorted((t, n) for n, (t, _, _) in self.timers.items() if t <= end)
            if not due:
                break
            self.now, n = due[0]
            _, every, fn = self.timers[n]
            again = fn()
            if again and n in self.timers:
                self.timers[n] = (self.now + every, every, fn)
            else:
                assert self.timers.pop(n, None), "a timer that runs was removed as well"
        self.now = end


class Kernel:
    LENGTH = {0: 12, 1: 90, 2: 8, 5: 20}      # the vendor's effects, ms

    def __init__(self, clock):
        self.clock, self.effect, self.play, self.log, self.broken = clock, None, None, [], False

    def ioctl(self, fd, op, arg):
        if self.broken:
            raise OSError(errno.ENODEV, "No such device")
        if op == 0x40044581:
            assert self.effect and arg == 7
            self.stop()
            self.effect = None
            return 0
        assert op == 0x40304580 and len(arg) == 48 and self.effect is None
        kind, number, _, _, _, length, _ = struct.unpack_from("=HhHHHHH", arg)
        assert number == -1
        if kind == 0x52:
            level = struct.unpack_from("=h", arg, 16)[0]
            assert 0 < level <= 0x7fff
            self.effect = ("on", level, length)
        else:
            waveform, _, magnitude = struct.unpack_from("=HHh", arg, 16)
            count, address = struct.unpack_from("=IQ", arg, 36)
            assert (kind, waveform) == (0x51, 0x5d) and 0 < magnitude <= 0x7fff
            if count == 24:         # a waveform: struct custom_fifo_data
                number, length, rate, data = struct.unpack("=III4xQ", (ctypes.c_char * 24).from_address(address).raw)
                self.effect = ("wave %d" % number, magnitude, 0)
                self.wave = rate, (ctypes.c_char * length).from_address(data).raw
                struct.pack_into("=h", arg, 2, 7)
                return 0
            if count != 6:          # the driver counts in bytes, and takes anything else without a word
                self.effect = self.effect or ("nothing", 0, 0)
                struct.pack_into("=h", arg, 2, 7)
                return 0
            data = (ctypes.c_int16 * 3).from_address(address)
            if data[0] not in self.LENGTH:
                raise OSError(errno.EINVAL, "Invalid argument")
            data[2] = self.LENGTH[data[0]]
            self.effect = ("effect %d" % data[0], magnitude, 0)
        struct.pack_into("=h", arg, 2, 7)
        return 0

    def write(self, fd, data):
        _, _, kind, code, value = struct.unpack("=qqHHi", data)
        assert kind == 0x15
        if code == 0x60:
            assert self.play and self.play[0] == "on" and value
            self.log.append(("gain", value, self.clock.now))
        else:
            assert code == 7 and value == 1 and self.effect
            self.play = self.effect + (self.clock.now,)
        return len(data)

    def stop(self):
        if self.play:
            what, level, length, since = self.play
            self.log.append((what, level, self.clock.now - since))
            assert what != "on" or self.clock.now - since <= length
            self.play = None


class Reply(list):
    append_int32 = append_string16 = list.append


def load(clock):
    glib = types.SimpleNamespace(
        timeout_add=clock.timeout_add, timeout_add_seconds=clock.timeout_add_seconds, source_remove=clock.source_remove,
        MainLoop=lambda: types.SimpleNamespace(quit=lambda: clock.quits.append(clock.now), run=lambda: None),
        get_user_config_dir=lambda: clock.home + "/config", get_user_runtime_dir=lambda: clock.home)
    clock.quits = []
    monitor = types.SimpleNamespace(connect=lambda *a: None)
    gio = types.SimpleNamespace(FileMonitorFlags=types.SimpleNamespace(WATCH_MOVES=0), File=types.SimpleNamespace(
        new_for_path=lambda p: types.SimpleNamespace(monitor_file=lambda *a: monitor)))
    sys.modules["gi"] = types.ModuleType("gi")
    sys.modules["gi.repository"] = types.SimpleNamespace(GLib=glib, Gio=gio)
    clock.present, clock.added = True, []

    class Manager:
        def __init__(self, *args): pass
        def new_local_object(self, names, fn): return types.SimpleNamespace(new_reply=Reply, set_stability=lambda s: None)
        def is_present(self): return clock.present
        def add_service_sync(self, name, local): clock.added.append(name); return 0
    sys.modules["gbinder"] = types.SimpleNamespace(ServiceManager=Manager, STABILITY_VINTF=1)
    spec = importlib.util.spec_from_file_location("bridge", BRIDGE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Test(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.clock = Clock()
        self.clock.home = self.dir.name
        self.b = load(self.clock)
        self.kernel = Kernel(self.clock)
        self.phone = "Other"
        self.b.fcntl = types.SimpleNamespace(ioctl=self.kernel.ioctl)
        real = os
        self.b.os = types.SimpleNamespace(**{k: getattr(real, k) for k in dir(real) if not k.startswith("__")})
        self.b.os.open = lambda *a: 99
        self.b.os.write = self.kernel.write
        self.b.os.access = lambda *a: True
        self.b.find_motor = lambda: ("qcom-hv-haptics", "/dev/input/event1")
        self.b.phone_name = lambda: self.phone
        self.said = []
        self.b.log = self.said.append
        self.b.LIBRARIES = self.dir.name + "/vendor"
        os.mkdir(self.b.LIBRARIES)

    def start(self, phone="Other", percent=None):
        self.phone = phone
        self.s = self.b.Service()
        if percent is not None:
            self.set(percent, tell=False)
        self.assertTrue(self.s.watch())
        self.assertEqual(self.kernel.log, [], "nothing may vibrate at the start")
        self.assertIsNone(self.kernel.effect)

    def set(self, text, tell=True):
        os.makedirs(os.path.dirname(self.s.config), exist_ok=True)
        with open(self.s.config, "w") as f:
            f.write(str(text))
        if tell:
            self.s.changed()

    def call(self, code, *values):
        values = list(values)
        reader = types.SimpleNamespace(read_int32=lambda: (True, values.pop(0)), read_float=lambda: (True, values.pop(0)))
        reply, status = self.s.handler(types.SimpleNamespace(init_reader=lambda: reader), code, 0)
        return reply

    def vibrate(self, ms, amplitude, off=None):
        """As Android does: on, the amplitude, off at the end"""
        self.kernel.log.clear()
        self.call(3, ms)
        self.clock.run(1)
        self.call(6, amplitude)
        self.clock.run(ms if off is None else off)
        self.call(2)
        self.clock.run(300)
        self.assertIsNone(self.kernel.play)
        self.assertIsNone(self.kernel.effect)
        return self.kernel.log[:]

    def test_layout_is_the_kernels(self):
        source = """#include <stdio.h>
#include <stddef.h>
#include <linux/input.h>
int main(){struct ff_effect e;printf("%zu %zu %zu %zu %zu %zu %lx %lx %x %x %x %x %x %zu",sizeof e,offsetof(struct ff_effect,id),
offsetof(struct ff_effect,replay),offsetof(struct ff_effect,u.periodic.magnitude),offsetof(struct ff_effect,u.periodic.custom_len),
offsetof(struct ff_effect,u.periodic.custom_data),(long)EVIOCSFF,(long)EVIOCRMFF,EV_FF,FF_PERIODIC,FF_CONSTANT,FF_CUSTOM,FF_GAIN,sizeof(struct input_event));}"""
        exe = self.dir.name + "/layout"
        try:
            subprocess.run(["cc", "-x", "c", "-", "-o", exe], input=source, text=True, check=True)
        except (OSError, subprocess.CalledProcessError):
            self.skipTest("no compiler with the kernel's headers")
        self.assertEqual(subprocess.run([exe], capture_output=True, text=True).stdout,
                         "48 2 10 20 36 40 40304580 40044581 15 51 52 5d 60 24")

    def test_answers(self):
        self.start()
        self.assertEqual(self.call(1), [0, 4])
        self.assertEqual(self.call(5), [0, 4, 0, 1, 2, 5])
        self.assertEqual(self.call(0x00ffffff), [0, 2])
        self.assertEqual(self.call(0x00fffffe), [0, self.b.HASH])
        for code in range(7, 31):
            self.assertEqual(self.call(code)[0], 0xfffffff9)
        self.assertIsNone(self.call(99))
        self.assertEqual(self.call(4, 3, 1)[0], 0xfffffff9)         # an effect the motor has not
        self.assertEqual(self.clock.added, [self.b.NAME])

    def test_as_android_asks(self):
        self.start()
        self.assertEqual(self.vibrate(1000, 1.0), [("on", 0x7fff, 1000)])
        self.assertEqual(self.vibrate(1000, 0.1), [("on", 3276, 1000)])
        self.assertEqual(self.vibrate(20, 0.5), [("on", 16383, 20)])
        self.assertEqual(self.vibrate(1000, 1.0, off=100), [("on", 0x7fff, 100)])
        self.assertEqual(self.vibrate(1000, 0.0), [])

    def test_without_an_amplitude(self):
        self.start()
        self.call(3, 40)
        self.clock.run(200)
        self.assertEqual(self.kernel.log, [("on", 0x7fff, 40)])

    def test_android_gone_silent(self):
        """No off(): it ends all the same"""
        self.start()
        self.call(3, 500); self.call(6, 1.0)
        self.clock.run(2000)
        self.assertEqual(self.kernel.log, [("on", 0x7fff, 500)])
        self.call(3, 2 ** 31 - 1); self.call(6, 1.0)
        self.clock.run(10 ** 6)
        self.assertEqual(self.kernel.log[1], ("on", 0x7fff, 60000))

    def test_a_wave(self):
        self.start(percent=50)
        self.call(3, 1000)
        for a in (0.2, 0.4, 0.0, 1.0):
            self.call(6, a)
            self.clock.run(100)
        self.call(2)
        self.assertEqual(self.kernel.log, [("gain", 6553, 100), ("on", 3276, 200), ("on", 16383, 100)])

    def test_nothing_phone(self):
        """Taps at half, long ones at 8 %, which the maintainer found right"""
        self.start("Spacewar")
        self.assertEqual(self.vibrate(20, 1.0), [("on", 16383, 20)])
        self.assertEqual(self.vibrate(1000, 1.0), [("on", int(0.08 * 0x7fff), 1000)])
        self.assertEqual([self.call(4, 0, s) for s in (0, 1, 2)], [[0, 12]] * 3)
        self.call(2)
        self.assertEqual([x[:2] for x in self.kernel.log[1:]], [("effect 0", 8191), ("effect 0", 12287), ("effect 0", 16383)])
        for ms in range(10, 1000, 10):              # never more than a tap gets, whatever the length
            self.assertLessEqual(self.vibrate(ms, 1.0)[0][1], 16383)

    def test_stronger(self):
        self.start(percent=200)
        self.assertEqual(self.vibrate(20, 0.4), [("on", int(0.8 * 0x7fff), 20)])
        self.assertEqual(self.vibrate(20, 1.0), [("on", 0x7fff, 40)])           # Android's off() does not cut it
        self.assertEqual(self.vibrate(1000, 1.0), [("on", 0x7fff, 1000)])
        self.kernel.log.clear()
        for effect, strength, ms in ((2, 1, 20), (0, 2, 20), (5, 0, 20), (1, 2, 90)):
            self.assertEqual(self.call(4, effect, strength), [0, ms])
            self.clock.run(1000)
        # A push from the limit on; a double click stays what it is
        self.assertEqual([x[:2] for x in self.kernel.log], [("on", 0x5fff), ("on", 0x7fff), ("effect 5", 0x7ffe), ("effect 1", 0x7fff)])
        self.assertEqual([x[2] for x in self.kernel.log[:2]], [20, 20])

    def test_a_new_one_replaces_a_longer_tap(self):
        self.start(percent=200)
        self.call(3, 20); self.call(6, 1.0)
        self.clock.run(25)
        self.call(3, 500); self.call(6, 0.1)
        self.clock.run(1000)
        self.assertEqual(self.kernel.log, [("on", 0x7fff, 25), ("on", 6553, 500)])

    def test_off(self):
        self.start(percent=0)
        self.assertEqual(self.vibrate(20, 1.0) + self.vibrate(1000, 1.0), [])
        self.assertEqual(self.call(4, 0, 2), [0, 20])
        self.clock.run(1000)
        self.assertEqual(self.kernel.log, [])

    def test_change_and_preview(self):
        self.start("Spacewar")
        with open(self.s.status_file) as f:
            status = json.load(f)
        self.assertEqual((status["strength"], status["default"], status["max"], status["android"]), (50, 50, 200, False))
        self.set(50)
        self.clock.run(1000)
        self.assertEqual(self.kernel.log, [], "the same strength again is no change")
        self.set(100)
        self.clock.run(2000)
        self.assertEqual([x[:2] for x in self.kernel.log], [("effect 0", 0x5fff), ("on", int(0.16 * 0x7fff))])
        self.assertIsNone(self.kernel.effect)
        with open(self.s.status_file) as f:
            self.assertEqual(json.load(f)["strength"], 100)
        self.set(100000)
        self.assertEqual(self.s.percent, 200)
        self.set("x")
        self.assertEqual(self.s.percent, 50)

    def test_a_phone_without_effects_of_its_own(self):
        """The Nothing Phone (1): the driver has none, the library Qualcomm's sample for two. 45 % of a push
        of 20 ms is what the maintainer found right, and it must follow the slider all the way"""
        self.kernel.LENGTH = {}
        self.vendor([{0: (8000, bytes([127] * 47)), 1: (8000, bytes([127] * 47))}])
        self.start("Spacewar")
        self.assertEqual(self.call(5), [0, 5, 0, 2, 3, 4, 5])
        self.assertEqual(self.call(4, 1, 1)[0], 0xfffffff9)                     # a double click: Android's two
        def felt(percent, effect=0, strength=1):
            self.set(percent, tell=False); self.s.changed(); self.clock.run(3000)
            self.kernel.log.clear()
            ms = self.call(4, effect, strength)[1]
            self.clock.run(1000)
            self.assertEqual(ms, self.kernel.log[0][2])
            android = self.kernel.log[:]
            self.assertEqual(self.vibrate({0: 20, 2: 10, 5: 30}[effect], 1.0) if strength == 1 else android, android)
            return android
        self.assertEqual(felt(45), [("on", int(0.45 * 0x7fff), 20)])
        self.assertEqual(felt(100), [("on", 0x7fff, 20)])
        self.assertEqual(felt(200), [("on", 0x7fff, 40)])
        self.assertEqual(felt(45, 2), [("on", int(0.45 * 0x7fff), 10)])
        self.assertEqual(felt(45, 5), [("on", int(0.45 * 0x7fff), 30)])
        self.assertLess(felt(45, 0, 0)[0][1], felt(45, 0, 1)[0][1])
        power = [x[1] * x[2] for p in range(5, 201, 5) for x in felt(p)]
        self.assertTrue(all(a < b for a, b in zip(power, power[1:])), "each step is stronger")
        self.set(0, tell=False); self.s.changed(); self.kernel.log.clear()
        self.assertEqual(self.call(4, 0, 1), [0, 20]); self.clock.run(100); self.assertEqual(self.kernel.log, [])

    def test_first_sample_without_effects(self):
        self.kernel.LENGTH = {}
        self.start("Spacewar")
        self.set(100); self.clock.run(3000)
        self.assertEqual(self.kernel.log, [("on", 0x7fff, 20), ("on", int(0.16 * 0x7fff), 300)])

    def test_preview_with_android_vibrating(self):
        self.start()
        self.set(120)
        self.clock.run(200)
        self.call(3, 1000); self.call(6, 0.5)       # Android's wins, and the preview's second half is off
        self.clock.run(3000)
        self.assertEqual([x[0] for x in self.kernel.log], ["effect 0", "on"])
        self.assertEqual(self.kernel.log[1][2], 1000)

    def test_no_phone_name_yet(self):
        """Not at full strength on a phone that is only not known yet"""
        self.phone = ""
        self.s = self.b.Service()
        self.assertTrue(self.s.watch())
        self.assertIsNone(self.s.vibrator)
        self.phone = "Spacewar"
        self.assertTrue(self.s.watch())
        self.assertEqual(self.s.percent, 50)

    def test_no_motor(self):
        self.b.find_motor = lambda: (None, None)
        s = self.b.Service()
        self.assertEqual([s.watch() for _ in range(60)], [True] * 59 + [False])
        self.assertEqual((self.clock.added, len(self.clock.quits), s.failed), ([], 1, False))
        self.assertFalse(os.path.exists(s.status_file))

    @staticmethod
    def library(tables):
        """An ELF file with nothing in it but the vendor's tables"""
        data, rows = b"", struct.pack("<Q", 0x8000)
        for table in tables:
            for number, (rate, wave) in table.items():
                rows += struct.pack("<IIIIQ", number, len(wave), rate, 0, 0x400 + len(data))
                data += wave
        names = b"\0.rodata\0.data.rel.ro\0.shstrtab\0"
        body = b"\0" * (0x400 - 64) + data
        at_rows = 64 + len(body); at_names = at_rows + len(rows); at_sections = at_names + len(names)
        def section(name, kind, address, offset, size):
            return struct.pack("<IIQQQQIIQQ", name, kind, 0, address, offset, size, 0, 0, 0, 0)
        head = b"\x7fELF\x02\x01" + b"\0" * 34 + struct.pack("<Q", at_sections) + b"\0" * 12 + struct.pack("<HH", 4, 3)
        return (head + body + rows + names + section(0, 0, 0, 0, 0) + section(1, 1, 0x400, 0x400, len(data))
                + section(9, 1, 0x8000, at_rows, len(rows)) + section(22, 3, 0, at_names, len(names)))

    def vendor(self, tables, named=True):
        for name, content in (("", b"x\0"), ("OL", b"x\0libqtivibratoreffectoffload.so\0libqtivibratoreffect.this.so\0" if named else b"x")):
            with open(self.b.LIBRARIES + "/vendor.qti.hardware.vibrator%s.impl.so" % name, "wb") as f:
                f.write(content)
        with open(self.b.LIBRARIES + "/libqtivibratoreffectoffload.so", "wb") as f:
            f.write(self.library([{0: (8000, b"\x02" * 80)}]))
        for name, content in (("this", self.library(tables)), ("another", self.library([{0: (8000, b"\x01" * 80)}]))):
            with open(self.b.LIBRARIES + "/libqtivibratoreffect.%s.so" % name, "wb") as f:
                f.write(content)

    def test_the_vendors_waveforms(self):
        """As the Ace 5's library: Android's primitives first, then its effects, two of them the same"""
        click, heavy = bytes(range(1, 209)), b"\x7e" * 439
        self.vendor([{0: (24000, bytes(9)), 1: (24000, b"\x01" * 100)},
                     {0: (24000, click), 1: (24000, bytes(1000) + click), 2: (24000, click), 5: (24000, heavy)}])
        self.start(percent=100)
        self.assertEqual(sorted(self.s.vibrator.motor.waves), [0, 1, 2])        # 3 and 4 are missing: the row ends
        self.vendor([{0: (24000, bytes(9)), 1: (24000, b"\x01" * 100)},
                     {i: (24000, heavy if i == 5 else click) for i in range(6)}])
        self.start(percent=100)
        self.assertEqual(self.call(5), [0, 6, 0, 1, 2, 3, 4, 5])
        self.assertEqual(self.call(4, 0, 1), [0, 9])
        self.assertEqual(self.kernel.wave, (24000, click))
        self.assertEqual(self.call(4, 5, 2), [0, 19])
        self.assertEqual(self.kernel.wave, (24000, heavy))
        self.set(20, tell=False); self.s.changed(); self.clock.run(1000)
        self.set(200, tell=False); self.s.changed(); self.clock.run(1000)
        self.call(4, 0, 1); self.clock.run(1000)
        self.assertEqual([x[:2] for x in self.kernel.log],
                         [("wave 0", 0x5fff), ("wave 5", 0x7fff), ("wave 5", 0x7fff // 5), ("wave 5", 0x7fff), ("wave 5", 0x7fff)])

    def test_ace5(self):
        """Android's click as the maintainer found it right: the vendor's heavy one, at full strength"""
        self.vendor([{i: (24000, bytes([1 + i]) * (439 if i == 5 else 208)) for i in range(6)}])
        self.start("OP5D2BL1")
        self.assertEqual((self.s.percent, self.s.default), (200, 200))
        self.assertEqual(self.call(4, 0, 1), [0, 19])
        self.clock.run(1000)
        self.assertEqual([x[:2] for x in self.kernel.log], [("wave 5", 0x7fff)])

    def test_no_or_broken_waveforms(self):
        self.vendor([{0: (24000, b"\x01" * 10)}], named=False)
        self.start(); self.assertEqual(self.s.vibrator.motor.waves, {})
        self.vendor([{0: (24000, b"\x01" * 10)}])
        path = self.b.LIBRARIES + "/libqtivibratoreffect.this.so"
        with open(path, "rb") as f:
            whole = f.read()
        for size in (0, 5, 40, 63, 200, len(whole) - 100):
            with open(path, "wb") as f:
                f.write(whole[:size])
            self.assertEqual(self.b.vendor_waves(), {}, size)

    def test_the_real_libraries(self):
        """VIBRATOR_LIBRARIES: a folder with the phones' own, which are the vendors' and not in here"""
        folder = os.environ.get("VIBRATOR_LIBRARIES")
        if not folder:
            self.skipTest("VIBRATOR_LIBRARIES is not set")
        def waves(name):
            with open(folder + "/" + name, "rb") as f:
                return {k: (r, len(w)) for k, (r, w) in self.b.read_waves(f.read()).items()}
        self.assertEqual(waves("libqtivibratoreffect.oplus.giuliac.so"),
                         {0: (24000, 208), 1: (24000, 2648), 2: (24000, 208), 3: (24000, 392), 4: (24000, 392), 5: (24000, 439)})
        self.assertEqual(waves("p1.so"), {0: (8000, 47), 1: (8000, 47)})

    def test_used_by_android(self):
        """Not one that has started before the bridge, and uses the vendor's HAL"""
        def used():
            with open(self.s.status_file) as f:
                return json.load(f)["android"]
        self.start()
        self.assertFalse(used())
        self.call(0x00ffffff); self.assertFalse(used())
        self.call(1); self.assertTrue(used())
        self.clock.present = False; self.s.watch(); self.assertFalse(used())
        self.clock.present = True; self.s.watch(); self.assertFalse(used())

    def again(self, percent):
        self.kernel.log.clear()
        self.set(percent)
        self.clock.run(3000)
        self.assertIsNone(self.kernel.effect)
        return self.kernel.log[:]

    def test_a_new_strength_plays_androids_last_one(self):
        """The same as Android then gets at that strength, for each kind"""
        self.start("Spacewar")
        for ms, amplitude in ((20, 1.0), (30, 0.6), (100, 1.0), (500, 0.8)):
            self.set(50, tell=False); self.s.changed(); self.clock.run(3000)
            self.vibrate(ms, amplitude)
            for percent in (80, 200, 20):
                felt = self.again(percent)
                self.assertEqual(felt, self.vibrate(ms, amplitude), (ms, amplitude, percent))
        self.call(4, 5, 1); self.clock.run(1000)
        self.assertEqual([x[:2] for x in self.again(100)], [("effect 5", 0x5fff)])
        self.assertEqual([x[:2] for x in self.again(50)], [("effect 5", 0x5fff // 2)], "it comes again each time")
        self.vibrate(1000, 1.0); self.assertEqual(self.again(70), [("on", int(0.7 * 0.16 * 0x7fff), 600)])  # but not for long

    def test_again_after_a_wave(self):
        self.start()
        self.call(3, 400)
        for a in (0.2, 0.6, 0.0, 0.3):
            self.call(6, a); self.clock.run(100)
        self.call(2)
        self.assertEqual(self.again(50), [("on", int(0.3 * 0x7fff), 400)])
        self.assertEqual(self.vibrate(300, 0.0), [])            # nothing to feel, so not that one
        self.assertEqual(self.again(100), [("on", int(0.6 * 0x7fff), 400)])

    def test_the_log_has_each_kind_once(self):
        self.start()
        for _ in range(3):
            self.vibrate(20, 0.5); self.call(4, 0, 1)
        self.set(120); self.clock.run(1000)
        self.assertEqual([x for x in self.said if "asks" in x],
                         ["Android asks for 20 ms at 50 %", "Android asks for effect 0, strength 1"])

    def test_android_stops_and_comes_back(self):
        self.start()
        self.call(3, 5000); self.call(6, 1.0)
        self.clock.present = False
        self.s.watch()
        self.assertIsNone(self.kernel.effect)
        self.clock.present = True
        self.s.watch()
        self.assertEqual(len(self.clock.added), 2)

    def test_the_device_fails(self):
        self.start()
        self.kernel.broken = True
        self.assertEqual(self.call(3, 20), [0])
        self.call(6, 1.0)
        self.assertTrue(self.s.failed and self.clock.quits)


if __name__ == "__main__":
    unittest.main()
