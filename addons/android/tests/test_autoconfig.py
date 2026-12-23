#!/usr/bin/python3 -B
"""waydroid-autoconfig against made-up phones: a vendor folder and an lxc-attach that answers for
Halium. The first is this port's phone, whose results are compared with the configuration that is
built into its own Android image and known to work. Needs no phone and no root."""
import json, os, re, stat, subprocess, sys, tempfile, time, unittest
import xml.etree.ElementTree as ET

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../autoconfig/waydroid-autoconfig")
FAKE = '''#!/usr/bin/python3
import json, os, sys, time
f = json.load(open(os.path.join(os.path.dirname(__file__), "facts.json"))); a = sys.argv[4:]
late = lambda x: any(k in x and time.time() < t for k, t in f["late"].items())
f["hidl"] = [x for x in f["hidl"] if not late(x)]; f["aidl"] = [x for x in f["aidl"] if not late(x)]
if a[0].endswith("getprop"): print(f["props"].get(a[1], ""))
elif a[0].endswith("lshal"): print("\\n".join("DM,FC Y %s 0/2 123" % h for h in f["hidl"]))
elif a[0].endswith("service"): print("Service %s: %s" % (a[2], "found" if a[2] in f["aidl"] else "not found"))
'''
ALLOC = "android.hardware.graphics.allocator"
VIB = "android.hardware.vibrator.IVibrator/default"
C2_RC = """service vendor-qti-media-c2-hal-1-0 /vendor/bin/hw/%s
    class hal
    user mediacodec
    group mediadrm camera drmrpc system
    ioprio rt 4
    writepid /dev/cpuset/foreground/tasks"""


def hal(fmt, name, version="", fq=""):
    return '<manifest version="1.0" type="device"><hal format="%s"><name>%s</name>%s%s</hal></manifest>' % (
        fmt, name, "<version>%s</version>" % version if version else "", "<fqname>%s</fqname>" % fq if fq else "")


class Phone:
    def __init__(self, props=None, hidl=(), aidl=(), files=None):
        self.d = tempfile.TemporaryDirectory()
        self.bin, self.vendor, self.work = (os.path.join(self.d.name, x) for x in ("bin", "vendor", "work"))
        for x in (self.bin, self.vendor, self.work):
            os.mkdir(x)
        with open(self.bin + "/facts.json", "w") as f:
            json.dump({"props": props or {}, "hidl": list(hidl), "aidl": list(aidl), "late": {}}, f)
        with open(self.bin + "/lxc-attach", "w") as f:
            f.write(FAKE)
        os.chmod(self.bin + "/lxc-attach", 0o755)
        for rel, text in (files or {}).items():
            p = os.path.join(self.vendor, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as f:
                f.write(text if isinstance(text, bytes) else text.encode())

    def late(self, **seconds):
        """These services start only after so many seconds"""
        with open(self.bin + "/facts.json") as f:
            facts = json.load(f)
        facts["late"] = {k: time.time() + v for k, v in seconds.items()}
        with open(self.bin + "/facts.json", "w") as f:
            json.dump(facts, f)

    def run(self, *args, fails=False):
        r = subprocess.run([sys.executable, "-I", "-B", TOOL, "--vendor", self.vendor, "--root", self.work,
                            "--waydroid", self.d.name + "/waydroid", "--sessions", self.d.name + "/sessions", *args],
                           env={"PATH": self.bin + ":/usr/bin:/bin"}, capture_output=True, text=True)
        assert (r.returncode != 0) == fails, r.stderr
        return r.stdout

    def read(self, rel):
        with open(os.path.join(self.work, "overlay/vendor", rel)) as f:
            return f.read()

    def tree(self):
        top = os.path.join(self.work, "overlay/vendor")
        return sorted(os.path.relpath(os.path.join(d, f), top) for d, ds, fs in os.walk(top)
                      for f in fs + [x for x in ds if os.path.islink(os.path.join(d, x))])

    def hals(self, name):
        root = ET.fromstring(self.read("etc/vintf/manifest/" + name))
        return [(h.get("format"), h.findtext("name"), h.findtext("version"), h.findtext("fqname")) for h in root.iter("hal")]


def ace5():
    return Phone({"ro.vendor.build.version.sdk": "36", "ro.board.platform": "pineapple",
                  "vendor.media.target_variant": "_pineapple"},
                 ["android.hardware.media.c2@1.0::IComponentStore/default", "android.hardware.media.c2@1.2::IComponentStore/default",
                  "android.hardware.media.c2@1.1::IComponentStore/default", "android.hardware.media.c2@1.2::IComponentStore/software"],
                 [ALLOC + ".IAllocator/default", "android.hardware.ir.IConsumerIr/default", VIB],
                 {"bin/hw/vendor.qti.media.c2@1.0-service": b"\x7fELF\x02", "bin/hw/vendor.dolby.media.c2@1.0-service": b"\x7fELF\x02",
                  "etc/init/vendor.qti.media.c2@1.0-service.rc": C2_RC % "vendor.qti.media.c2@1.0-service",
                  "etc/init/dolby.rc": "service d /vendor/bin/hw/vendor.dolby.media.c2@1.0-service\n    class core\n",
                  "etc/seccomp_policy/codec2.vendor.base-arm64.policy": "x", "etc/seccomp_policy/codec2.vendor.ext-arm64.policy": "x",
                  "etc/media_codecs_pineapple.xml": '<Include href="media_codecs_c2_audio.xml"/> c2.qti.avc.decoder',
                  "etc/media_codecs_c2_audio.xml": "x", "etc/media_pineapple/video_system_specs.json": "x",
                  "lib64/hw/android.hardware.graphics.mapper@4.0-impl-qti-display.so": "x",
                  "etc/vintf/manifest/vib.xml": hal("aidl", "android.hardware.vibrator", "2", "IVibrator/default"),
                  "etc/vintf/manifest/cam.xml": hal("aidl", "android.hardware.camera.provider", "1", "ICameraProvider/vendor_qti/0")})


class Test(unittest.TestCase):
    def test_ace5_as_its_own_image(self):
        """WAYDROID_DEVICE_TREE: device/waydroid/waydroid with this port's patches"""
        p = ace5()
        out = p.run()
        self.assertNotIn("WARNING", out)
        tree = os.environ.get("WAYDROID_DEVICE_TREE")
        if not tree:
            self.skipTest("WAYDROID_DEVICE_TREE is not set")
        def hals(path):
            return [(h.get("format"), h.findtext("name"), h.findtext("version"), h.findtext("fqname")) for h in ET.parse(path).getroot().iter("hal")]
        def commands(text):
            return [" ".join(l.split()) for l in text.splitlines() if l.strip() and not l.strip().startswith("#")]
        for name in ("aidl_allocator", "ir", "vibrator", "qti_c2"):
            f = "manifest_host_%s.xml" % name
            self.assertEqual(p.hals(f), hals("%s/configs/%s" % (tree, f)), f)
        with open(tree + "/configs/init.host_qti_c2.rc") as f:
            self.assertEqual(commands(p.read("etc/init/init.host_qti_c2.rc")), commands(f.read()))
        self.assertEqual(p.hals("manifest_allocator_hidl4.xml"), [])
        self.assertIn("setprop vendor.media.target_variant _pineapple", p.read("etc/init/waydroid-autoconfig.rc"))
        top = os.path.join(p.work, "overlay/vendor/")
        for rel, target in (("etc/media_codecs_c2.xml", "../../vendor_extra/etc/media_codecs_pineapple.xml"),
                            ("etc/media_codecs_c2_audio.xml", "../../vendor_extra/etc/media_codecs_c2_audio.xml"),
                            ("etc/media_pineapple", "../../vendor_extra/etc/media_pineapple"),
                            ("lib64/hw/android.hardware.graphics.mapper@4.0-impl-qti-display.so",
                             "../../../vendor_extra/lib64/hw/android.hardware.graphics.mapper@4.0-impl-qti-display.so")):
            self.assertEqual(os.readlink(top + rel), target)

    def specs(self, plugins):
        p = ace5()
        folder = os.path.join(p.vendor, "etc/media_pineapple/")
        text = '{ // settings\n  "QC2CodecPlugins": [\n%s  ],\n  "QC2PostProcessingFilters": {"vppFilter": ["c2.qti.vpp.filter"]} }\n' % plugins
        with open(folder + "video_system_specs.json", "w") as f:
            f.write(text)
        with open(folder + "other.json", "w") as f:
            f.write("{}")
        return p, p.run()

    def test_plugin_that_waits_forever(self):
        vpp, a, b = '    //#ifdef X\n    "libqc2vppfilter.so"', '    "liba.so"', '    "libb.so"'
        for plugins, left in ((vpp + ",\n    //#endif\n" + a + ",\n" + b + "\n", ["liba.so", "libb.so"]),
                              (a + ",\n" + vpp + ",\n" + b + "\n", ["liba.so", "libb.so"]),
                              (a + ",\n" + vpp + "\n", ["liba.so"]), (vpp + "\n", [])):
            p, out = self.specs(plugins)
            self.assertIn("without the post-processing plug-in", out)
            text = p.read("etc/media_pineapple/video_system_specs.json")
            settings = json.loads(re.sub(r"//[^\n]*", "", text))
            self.assertEqual(settings["QC2CodecPlugins"], left)
            self.assertIn("vppFilter", settings["QC2PostProcessingFilters"])
            self.assertEqual(os.readlink(os.path.join(p.work, "overlay/vendor/etc/media_pineapple/other.json")),
                             "../../../vendor_extra/etc/media_pineapple/other.json")
            p.run("--remove")
            self.assertEqual(p.tree(), [])

    def test_without_that_plugin_the_folder_is_linked(self):
        p, out = self.specs('    "liba.so"\n')
        self.assertNotIn("post-processing", out)
        self.assertEqual(os.readlink(os.path.join(p.work, "overlay/vendor/etc/media_pineapple")), "../../vendor_extra/etc/media_pineapple")

    def android11(self, extra=()):
        # as the Nothing Phone (1), from the Droidian addon's table
        return Phone({"ro.vndk.version": "30", "ro.vendor.build.version.sdk": "30", "vendor.media.target_variant": "_yupik_v1"},
                     ["android.hardware.graphics.allocator@3.0::IAllocator/default", "android.hardware.graphics.allocator@4.0::IAllocator/default",
                      "android.hardware.camera.provider@2.4::ICameraProvider/legacy/0", "android.hardware.camera.provider@2.4::ICameraProvider/external/0",
                      "android.hardware.media.c2@1.0::IComponentStore/default"] + list(extra), [VIB],
                     {"bin/hw/vendor.qti.media.c2@1.0-service": b"\x7fELF\x01", "etc/init/c2.rc": C2_RC % "vendor.qti.media.c2@1.0-service",
                      "etc/seccomp_policy/codec2.vendor.base-arm.policy": "x", "etc/media_codecs_yupik_v1.xml": "c2.qti",
                      "etc/vintf/manifest.xml": hal("aidl", "android.hardware.vibrator", "", "IVibrator/default")})

    def test_android11(self):
        p = self.android11()
        out = p.run()
        self.assertNotIn("etc/vintf/manifest/manifest_allocator_hidl4.xml", p.tree())
        self.assertEqual(p.hals("manifest_host_hidl_camera.xml"), [("hidl", "android.hardware.camera.provider", None, "@2.4::ICameraProvider/legacy/0")])
        self.assertEqual(p.hals("manifest_host_vibrator.xml")[0][2], "1")
        self.assertEqual(p.hals("manifest_host_qti_c2.xml")[0][3], "@1.0::IComponentStore/default")
        self.assertIn("codec2.vendor.base-arm.policy", p.read("etc/init/init.host_qti_c2.rc"))
        self.assertIn("WARNING a VNDK 30 vendor", out)
        self.assertNotIn("etc/vintf/manifest/manifest_host_ir.xml", p.tree())

    def test_android11_libraries(self):
        p = self.android11()
        os.makedirs(p.vendor + "/lib/egl"); os.makedirs(p.vendor + "/lib64/egl")
        compat = os.path.join(p.d.name, "compat")
        for lib in ("lib", "lib64"):
            os.makedirs("%s/30/%s" % (compat, lib))
            for name in ("libion.so", "libui.so"):
                with open("%s/30/%s/%s" % (compat, lib, name), "w") as f:
                    f.write(lib + name)
        with open(compat + "/30.conf", "w") as f:
            f.write("# note\nlib=/vendor/lib/vndk-30:/vendor_extra/lib\nlib64=/vendor/lib64/vndk-30:/vendor_extra/lib64\ngpu=libion.so\n")
        out = p.run("--compat", compat)
        self.assertNotIn("WARNING", out)
        # the service is 32-bit, so only that side in whole; the driver is there in both
        libraries = ["lib/libion.so", "lib/vndk-30/libion.so", "lib/vndk-30/libui.so", "lib64/libion.so"]
        self.assertEqual([f for f in p.tree() if f.startswith("lib")], libraries)
        self.assertEqual(p.read("lib64/libion.so"), "lib64libion.so")
        self.assertIn("setenv LD_LIBRARY_PATH /vendor/lib/vndk-30:/vendor_extra/lib\n", p.read("etc/init/init.host_qti_c2.rc"))
        # copied once: the same files at the next start, but one that was changed or cut short
        path = lambda rel: os.path.join(p.work, "overlay/vendor", rel)
        inodes = [os.stat(path(f)).st_ino for f in libraries]
        with open(path("lib/libion.so"), "w") as f:
            f.write("li")
        p.run("--compat", compat)
        self.assertEqual([os.stat(path(f)).st_ino for f in libraries[1:]], inodes[1:])
        self.assertEqual(p.read("lib/libion.so"), "liblibion.so")
        self.assertIn("copies lib/vndk-30/: 2 libraries", p.run("--dry-run", "--compat", compat))
        # gone with the libraries, and on --remove
        os.remove(compat + "/30/lib/libui.so")
        p.run("--compat", compat)
        self.assertNotIn("lib/vndk-30/libui.so", p.tree())
        p.run("--remove")
        self.assertEqual(p.tree(), [])
        self.assertFalse(os.path.exists(path("lib")))

    def test_newer_vendor_takes_no_libraries(self):
        p = ace5()
        os.makedirs(p.d.name + "/compat")
        p.run("--compat", p.d.name + "/compat")
        self.assertEqual([f for f in p.tree() if "vndk-" in f], [])

    def test_hidl_ir(self):
        p = self.android11(["android.hardware.ir@1.0::IConsumerIr/default"])
        p.run()
        self.assertEqual(p.hals("manifest_host_ir.xml")[0][0], "hidl")

    def test_older_allocators(self):
        for version, want in (("3.0", [("hidl", ALLOC, None, "@3.0::IAllocator/default")]), ("2.0", [])):
            p = Phone(hidl=["%s@%s::IAllocator/default" % (ALLOC, version)])
            p.run()
            self.assertEqual(p.hals("manifest_allocator_hidl4.xml"), want)

    def test_gralloc5(self):
        for m in (hal("native", "mapper", "5.0", ""), hal("native", "mapper", "", "@5.0/mediatek")):
            p = Phone(aidl=[ALLOC + ".IAllocator/default"], files={"etc/vintf/manifest/m.xml": m})
            self.assertIn("gralloc5", p.run())
            self.assertEqual(p.hals("manifest_allocator_hidl4.xml"), [])
            self.assertNotIn("etc/vintf/manifest/manifest_host_aidl_allocator.xml", p.tree())

    def test_nothing_known(self):
        p = Phone(files={"bin/hw/android.hardware.media.c2@1.2-mediatek": b"\x7fELF\x02"})
        out = p.run()
        self.assertIn("mediatek", out)
        self.assertIn("no allocator found", out)
        self.assertEqual(p.tree(), [])

    def test_other_files_stay(self):
        p = ace5()
        top = os.path.join(p.work, "overlay/vendor")
        os.makedirs(top + "/etc/vintf/manifest")
        for rel in ("etc/vintf/manifest/manifest_host_ir.xml", "etc/own.txt"):
            with open(os.path.join(top, rel), "w") as f:
                f.write("mine")
        self.assertIn("manifest_host_ir.xml: there is one in the overlay already", p.run())
        first = p.tree()
        self.assertEqual(p.read("etc/vintf/manifest/manifest_host_ir.xml"), "mine")
        p.run()
        self.assertEqual(p.tree(), first)
        for d, _, fs in os.walk(top):
            for f in fs:
                if not os.path.islink(os.path.join(d, f)):
                    self.assertTrue(os.stat(os.path.join(d, f)).st_mode & stat.S_IROTH)
        p.run("--remove")
        self.assertEqual(p.tree(), ["etc/own.txt", "etc/vintf/manifest/manifest_host_ir.xml"])
        self.assertFalse(os.path.exists(top + "/lib64"))

    def test_waits_for_late_services(self):
        p = ace5()
        p.late(allocator=1, vibrator=3)
        self.assertIn("vibrator: host AIDL", p.run("--wait", "20"))

    def test_halium_not_up_keeps_the_last_setup(self):
        p = ace5()
        p.run()
        first = p.tree()
        p.late(allocator=60, media=60, vibrator=60, ir=60)
        p.run("--wait", "1", fails=True)
        self.assertEqual(p.tree(), first)

    def test_location_only_with_its_bridge(self):
        gnss = "etc/vintf/manifest/manifest_host_gnss_bridge.xml"
        p = ace5()
        p.run()
        self.assertNotIn(gnss, p.tree())
        bridge = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)", "/x/waydroid-gnss-bridge.py"])
        try:
            time.sleep(0.2)
            self.assertIn("through its bridge", p.run())
            self.assertIn(gnss, p.tree())
        finally:
            bridge.kill(); bridge.wait()

    def test_vibration_bridge(self):
        def tell(pid):
            os.makedirs(p.d.name + "/sessions/32011", exist_ok=True)
            with open(p.d.name + "/sessions/32011/ut-android-vibration.json", "w") as f:
                f.write(pid if isinstance(pid, str) else json.dumps({"pid": pid}))
        p = ace5()
        bridge = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)", "/x/waydroid-vibrator-bridge.py"])
        try:
            time.sleep(0.2)
            self.assertNotIn("bridge, with", p.run())   # it runs, but has no motor (yet)
            tell(bridge.pid)
            self.assertIn("through its bridge, with a strength", p.run())
            self.assertEqual(p.hals("manifest_host_vibrator.xml"), [("aidl", "android.hardware.vibrator", "2", "IVibrator/default")])
            for old in (os.getpid(), "", "[]", '{"pid": null}'):
                tell(old)
                self.assertNotIn("bridge, with", p.run())
            p = Phone(hidl=["android.hardware.vibrator@1.3::IVibrator/default"])
            self.assertIn("HIDL only", p.run())
            tell(bridge.pid)
            self.assertNotIn("HIDL only", p.run())
            self.assertIn("etc/vintf/manifest/manifest_host_vibrator.xml", p.tree())
        finally:
            bridge.kill(); bridge.wait()

    def test_setup_assistant(self):
        p = ace5()
        top = p.work + "/overlay"
        hidden = top + "/system/system_ext/priv-app/LineageSetupWizard"
        tool = p.d.name + "/waydroid/tools/services/user_manager.py"
        os.makedirs(os.path.dirname(tool))
        for text, there in (("", False), ('SETUP_ASSISTANT = "/x"', True), ('SETUP_ASSISTANT = "/x"', True), ("", False)):
            with open(tool, "w") as f:
                f.write(text)
            p.run()
            self.assertEqual(os.path.lexists(hidden), there)
            if there:
                st = os.lstat(hidden)
                self.assertTrue(stat.S_ISCHR(st.st_mode) and st.st_rdev == 0)
        self.assertFalse(os.path.exists(top + "/system"))
        with open(tool, "w") as f:
            f.write("SETUP_ASSISTANT")
        os.makedirs(os.path.dirname(hidden)); open(os.path.dirname(hidden) + "/mine", "w").close()
        self.assertIn("hides system/system_ext/priv-app/LineageSetupWizard", p.run("--dry-run"))
        p.run(); p.run("--remove")
        self.assertEqual(os.listdir(os.path.dirname(hidden)), ["mine"])

    def test_look_only_writes_nothing(self):
        p = ace5()
        p.run("--dry-run"); p.run("--show")
        self.assertEqual(os.listdir(p.work), [])


if __name__ == "__main__":
    unittest.main()
