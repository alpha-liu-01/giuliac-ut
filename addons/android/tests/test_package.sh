#!/bin/bash
# The addon's installer in a real Ubuntu Touch system, on the build computer: UBports' root filesystem,
# emulated (qemu-user), in a throwaway Docker container, with a phone's vendor partition. Nothing
# outside the container is written. systemd does not run there: units are switched on and off, and
# checked, but not started. Halium's answers are made up from what the phone has.
#
# PART=1 to 6 runs only that part, so the six can run at the same time.
#
# Usage: addons/android/tests/test_package.sh ADDON ROOTFS VENDOR IMAGES [CHANNEL]
#   ADDON    out/ut-android-addon/ut-android-addon-<version>/
#   ROOTFS   the system/ folder of UBports' rootfs-*.tar.xz, unpacked
#   VENDOR   the vendor partition of an Android 11 phone, unpacked
#   IMAGES   out/waydroid-images-waydroid_arm64/
#   CHANNEL  a folder made by tools/waydroid/make-ota.sh http://127.0.0.1:8765, for part 5
set -euo pipefail
if [ "${1:-}" != inside ]; then
	args=() n=0
	for a in "$@"; do n=$((n + 1)); args+=(-v "$(realpath "$a"):/in/$n:ro"); done
	# A throwaway container: root and several users, mounts of its own, no network, sources read-only
	exec docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
		--tmpfs /w:exec,size=8g -v "$(realpath "$0"):/test.sh:ro" "${args[@]}" ${PART:+-e PART="$PART"} \
		debian:trixie bash /test.sh inside /in/1 /in/2 /in/3 /in/4 /in/5
fi
shift
ADDON=$1 ROOTFS=$2 VENDOR=$3 IMAGES=$4
W=/w; mkdir "$W"/{up,work,r}
R=$W/r A=/userdata/ut-android-addon
fresh() { # a phone just installed
	umount -R "$R" 2>/dev/null || true
	find "$W/up" "$W/work" -mindepth 1 -delete
	mount -t overlay -o "lowerdir=$ROOTFS,upperdir=$W/up,workdir=$W/work" overlay "$R"
	rm -f "$R/vendor" # a link to where Halium's partitions are
	mkdir -p "$R"/{proc,dev,sys,run/user/32011,tmp,userdata,vendor,home/phablet,var/lib/waydroid/{images,overlay/vendor},addon}
	mount -t proc proc "$R/proc"; mount --rbind /dev "$R/dev"
	mount --bind "$VENDOR" "$R/vendor"; mount --bind "$ADDON" "$R/addon"
	mount --bind "$IMAGES" "$R/var/lib/waydroid/images"
	# On a phone this is no overlay, which could not hide a file of another one
	umount "$W/plain" 2>/dev/null || true; mkdir -p "$W/plain"; mount -t tmpfs tmpfs "$W/plain"; mkdir "$W/plain/vendor"
	mount --bind "$W/plain" "$R/var/lib/waydroid/overlay"
	printf '[waydroid]\nimages_path = /var/lib/waydroid/images\nmount_overlays = True\n' >"$R/var/lib/waydroid/waydroid.cfg"
	chown 32011:32011 "$R/home/phablet" "$R/run/user/32011"
	# Stand-ins for what needs a running phone; systemctl does what it can without systemd
	mv "$R/usr/bin/systemctl" "$R/usr/bin/systemctl.real"
	cat >"$R/usr/bin/systemctl" <<'END'
#!/bin/sh
echo "$(id -un): $*" >>/tmp/systemctl.log
case " $* " in *" enable "* | *" disable "*)
	n=; for a; do [ "$a" = --now ] || n="$n $a"; done
	SYSTEMD_OFFLINE=1 exec systemctl.real -q $n ;;
*" is-active "*) echo inactive; exit 3 ;; esac
END
	cat >"$R/usr/bin/getprop" <<'END'
#!/bin/sh
[ "$1" = ro.vndk.version ] && { echo 30; exit; }
[ "$1" = vendor.media.target_variant ] && { echo _yupik_v1; exit; }
sed -n "s/^$1=//p" /vendor/build.prop | head -1
END
	cat >"$R/usr/bin/lxc-attach" <<'END'
#!/bin/sh
shift 3; program=${1##*/}; shift
case $program in
getprop) exec getprop "$1" ;;
lshal) for h in graphics.allocator@4.0::IAllocator/default camera.provider@2.4::ICameraProvider/legacy/0 media.c2@1.0::IComponentStore/default; do echo "DM,FC Y android.hardware.$h 0/2 1"; done ;;
service) case $2 in *vibrator*) echo "Service $2: found" ;; *) echo "Service $2: not found" ;; esac ;;
esac
END
	chmod 755 "$R"/usr/bin/{systemctl,getprop,lxc-attach}; : >"$R/tmp/systemctl.log"; chmod 666 "$R/tmp/systemctl.log"
}
on() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_UNAME="${KERNEL:-5.4.233}" "$@" 2>&1; }
install() { on /bin/sh /addon/install.sh "$@"; }
# Everything the installer may touch, but Python's cache
state() { (cd "$R" && find etc/systemd userdata home/phablet var/lib/waydroid/overlay var/lib/waydroid/autoconfig -printf '%p %y %m %U %l\n' 2>/dev/null || true) | LC_ALL=C sort; }
n=0 bad=0 out=
ok() { n=$((n + 1)); if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; tail -15 <<<"$out" | sed "s/^/     | /"; bad=1; fi; }
has() { grep -qF -- "$1" <<<"$out"; }

part() { [ -z "${PART:-}" ] || [ "$PART" = "$1" ]; }

if part 1; then # from nothing to gone again
fresh; before=$(state)
out=$(install --check); ok "--check writes nothing" '[ "$(state)" = "$before" ] && has "Nothing was written"'
ok "it knows this Waydroid" 'has "which the addon has patches for"'
ok "it sees the Android 11 vendor, and kernel 5.4" 'has "VNDK 30" && has "not on this phone (kernel 5.4"'
out=$(install) || { echo "$out"; exit 1; }
ok "installed" 'has "Installed." && [ -x "$R$A/bin/addon" ]'
ok "no shared folder on 5.4" '[ ! -e "$R$A/bin/waydroid-share" ] && [ ! -e "$R/etc/systemd/system/waydroid-share.path" ]'
ok "everything of the addon is root's, and only root may write" '[ -z "$(find "$R$A" \( ! -uid 0 -o -perm /022 \) ! -type l)" ]'
ok "the user's units are the user's" '[ "$(stat -c %u "$R/home/phablet/.config/systemd/user/waydroid-session.service")" = 32011 ]'
ok "at boot" '[ -L "$R/etc/systemd/system/multi-user.target.wants/ut-android-addon.service" ]'
ok "the bridge in the session" '[ -L "$R/home/phablet/.config/systemd/user/default.target.wants/waydroid-gnss.service" ]'
ok "and the vibration's" '[ -L "$R/home/phablet/.config/systemd/user/default.target.wants/waydroid-vibrator.service" ] && [ -x "$R$A/bin/waydroid-vibrator-bridge.py" ]'
ok "no image is fetched, as there is one" '! has "Getting the Android image"'
ok "it says that this Lomiri needs the graphics addon" 'has "App windows: not by themselves"'
out=$(on systemd-analyze verify --recursive-errors=no /etc/systemd/system/ut-android-addon.service || true)
ok "systemd accepts the units" '! grep -q "ut-android-addon.*\(rror\|gnor\|nknown\|not exec\)" <<<"$out"'
on $A/bin/addon start >"$W/start"; out=$(<"$W/start"); ok "the patched Waydroid is shown" 'has "in use (1.6.3" && on test -e /usr/lib/waydroid/tools/helpers/systemd.py'
out=$(on /usr/bin/python3 -B -c 'import sys; sys.path.insert(0, "/usr/lib/waydroid"); import tools, tools.actions.container_manager as c; print("imported", c.__file__)' || true)
ok "it loads in Ubuntu Touch's Python" 'has "imported /usr/lib/waydroid/tools"'
out=$(on $A/bin/addon start); ok "starting twice" 'has "already in use"'
out=$(on $A/bin/waydroid-autoconfig --wait 5 || true); O=$R/var/lib/waydroid/overlay/vendor
ok "the hardware is found, with VNDK 30's libraries" 'has "with VNDK 30" && [ -f "$O/lib/libion.so" ] && [ -f "$O/lib/vndk-30/libui.so" ] && ! has WARNING'
hidden=$R/var/lib/waydroid/overlay/system/system_ext/priv-app/LineageSetupWizard
ok "the setup assistant is hidden" 'has "setup assistant: hidden" && [ -c "$hidden" ] && [ "$(stat -c %t:%T "$hidden")" = 0:0 ]'
mkdir -p "$W/up2/a" "$W/low/system/system_ext/priv-app/LineageSetupWizard" "$W/m"
mount -t overlay -o "lowerdir=$R/var/lib/waydroid/overlay:$W/low" overlay "$W/m"
ok "and overlayfs takes it so" '[ -d "$W/m/system/system_ext/priv-app" ] && [ ! -e "$W/m/system/system_ext/priv-app/LineageSetupWizard" ]'; umount "$W/m"
out=$(on $A/bin/addon status); ok "status" 'has "a window per app is possible" && has "camera: host HIDL provider legacy/0"'
first=$(state)
out=$(install) || { echo "$out"; exit 1; }
ok "installed over itself, in use: the same" '[ "$(state)" = "$first" ] && ! on test -e /usr/lib/waydroid/tools/helpers/systemd.py'
on $A/bin/addon start >/dev/null
out=$(on $A/bin/addon uninstall) || { echo "$out"; exit 1; }
after=$(state | grep -v "^home/phablet/.config\|^home/phablet/.local\|^var/lib/waydroid/autoconfig"); left=$(diff <(echo "$before") <(echo "$after") || true)
ok "uninstalled: nothing left" '[ -z "$left" ] || { echo "$left"; false; }'
ok "no file of ours in the home folder" '[ -z "$(find "$R/home/phablet" -name "waydroid-*")" ]'
ok "the system's own Waydroid again" '! on test -e /usr/lib/waydroid/tools/helpers/systemd.py'

fi; if part 6; then # the vibration bridge with Ubuntu Touch's Python, GLib and gbinder; the motor is made up
fresh; install >/dev/null
cat >"$R/tmp/bridge.py" <<'END'
import importlib.util, os, sys, time
spec = importlib.util.spec_from_file_location("bridge", sys.argv[1])
b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
class Motor:
    waves = {}
    def __init__(self, path, waves): self.t = time.monotonic(); self.what = None
    def say(self, *a): print("motor", *a, round(time.monotonic() - self.t, 1), flush=True)
    def effects(self): return {0: 12}
    def drive(self, level, ms): self.what = "on"; self.say("on", level)
    def play(self, effect, magnitude): self.what = "effect"; self.say("effect", effect, magnitude); return 12
    def stop(self):
        if self.what: self.say("stop", self.what); self.what = None
b.Motor = Motor
b.find_motor = lambda: ("qcom-hv-haptics", "/dev/null")
b.DEVICE = "/none"
s = b.Service()
def change():
    with open(s.config + ".new", "w") as f: f.write("120\n")
    os.rename(s.config + ".new", s.config)
    return False
b.GLib.timeout_add(500, change)
b.GLib.timeout_add(4000, lambda: os.kill(os.getpid(), 15) or False)
print("status", open(s.status_file).read() if s.watch() else "none", flush=True)
code = s.run()
print("end", code, os.path.exists(s.status_file), hasattr(b.gbinder, "STABILITY_VINTF"))
END
out=$(on XDG_RUNTIME_DIR=/run/user/32011 HOME=/home/phablet /usr/bin/python3 -B /tmp/bridge.py $A/bin/waydroid-vibrator-bridge.py || true)
ok "it starts, at the Nothing Phone's strength" 'has "\"strength\": 50" && has "qcom-hv-haptics at /dev/null, strength 50 %"'
ok "a new strength is noticed, and felt" 'has "strength 120 %" && has "motor on 32767" && has "motor on 6291" && has "motor stop on"'
ok "it ends in order" 'has "end 0 False True" || { echo "$out"; false; }'
out=$(on XDG_RUNTIME_DIR=/run/user/32011 HOME=/home/phablet /usr/bin/python3 -I -B -c 'import importlib.util, sys
spec = importlib.util.spec_from_file_location("b", sys.argv[1]); b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
print("motor", b.find_motor(), "phone", b.phone_name())' $A/bin/waydroid-vibrator-bridge.py || true)
ok "no motor here, and the phone's name" 'has "motor (None, None) phone Spacewar" || { echo "$out"; false; }'
on /bin/sh -c 'mkdir -p /home/phablet/.config/ut-android-addon; echo 80 >/home/phablet/.config/ut-android-addon/vibration-strength; chown -R 32011:32011 /home/phablet/.config/ut-android-addon'
printf '{"pid": 1, "motor": "m", "strength": 80, "default": 50}' >"$R/run/user/32011/ut-android-vibration.json"
out=$(on $A/bin/addon status); ok "the status has the strength" 'has "through its bridge, strength 80 %"'
on $A/bin/addon uninstall >/dev/null; ok "uninstalled: nothing of it left" '[ -z "$(find "$R/home/phablet" "$R/userdata" \( -name "*vibrat*" -o -name "*ut-android-addon*" \))" ]'

# The image by the installer; Waydroid only notes what it is asked
stub() { umount "$R/var/lib/waydroid/images"; mv "$R/usr/bin/waydroid" "$R/usr/bin/waydroid.real"
printf '#!/bin/sh\n[ "$1" = init ] || exit 0\necho "$*" >>/tmp/init.log\n[ -e /tmp/fails ] && { echo "ERROR: no network"; exit 0; }\ntouch /var/lib/waydroid/images/system.img; echo x >/var/lib/waydroid/images/vendor.img\n' >"$R/usr/bin/waydroid"; chmod 755 "$R/usr/bin/waydroid"; }
fresh; stub; out=$(install --check); ok "no image and no address: it says so" 'has "none is installed, and the addon has no address"'
out=$(install --check --images http://a/x); ok "--check with an address" 'has "Android image: from http://a/x" && [ ! -e "$R/tmp/init.log" ]'
touch "$R/tmp/fails"; out=$(install --images http://a/x/ || true); ok "a failed download: how to go on" 'has "Installed." && has "To try again: sudo '$A'/bin/addon images http://a/x" && ! grep -q "start.*waydroid-session" "$R/tmp/systemctl.log"'
rm "$R/tmp/fails"; out=$(on $A/bin/addon images http://a/x) || true
ok "again: the image, and Android's first start" 'has "Android starts for the first time" && grep -qx "init -f -c http://a/x/system -v http://a/x/vendor" "$R/tmp/init.log" && grep -q "^phablet: --user start --no-block waydroid-session.service" "$R/tmp/systemctl.log"'
: >"$R/tmp/init.log"; out=$(install); ok "an update leaves the image alone" 'has "Installed." && [ ! -s "$R/tmp/init.log" ]'
out=$(install --images || true); ok "--images without an address is only that" 'has "Installed." && [ ! -s "$R/tmp/init.log" ]'

fi; if part 2; then # other phones and systems
fresh; out=$(KERNEL=6.1.0 install) || { echo "$out"; exit 1; }
ok "kernel 6.1: the shared folder's units" '[ -L "$R/etc/systemd/system/multi-user.target.wants/waydroid-share.path" ] && [ -L "$R/etc/systemd/system/var-lib-waydroid-rootfs-vendor.mount.wants/waydroid-share.service" ]'
out=$(install --no-location) || { echo "$out"; exit 1; }
ok "an update without them: no links to nowhere" '[ -z "$(find "$R/etc/systemd/system" "$R/home/phablet/.config" \( -name "waydroid-share*" -o -name "waydroid-gnss*" \))" ]'
fresh; out=$(KERNEL=6.1.0 install --no-location) || { echo "$out"; exit 1; }
ok "--no-location" '[ ! -e "$R$A/bin/waydroid-gnss-bridge.py" ] && [ -z "$(find "$R/home/phablet" -name "waydroid-gnss*")" ]'

out=$(on $A/bin/addon uninstall) || { echo "$out"; exit 1; }
ok "uninstalled with the shared folder: nothing left" '[ -z "$(find "$R/etc/systemd" "$R/home/phablet" "$R/userdata" \( -name "waydroid-share*" -o -name "*ut-android-addon*" \))" ]'

fi; if part 3; then # a Waydroid it does not know, and a damaged one
fresh; echo "# new" >>"$R/usr/lib/waydroid/tools/helpers/run.py"
out=$(install) || { echo "$out"; exit 1; }; ok "a Waydroid it does not know: a warning" 'has "WARNING a version the addon has no patches for"'
out=$(on $A/bin/addon start); ok "and it stays as it is" 'has "They stay as they are" && ! on test -e /usr/lib/waydroid/tools/helpers/systemd.py'
out=$(on $A/bin/addon autoconfig || true); ok "the hardware is found all the same" 'has "camera: host HIDL provider"'

fresh; umount "$R/var/lib/waydroid/overlay"; mkdir -p "$R/var/lib/waydroid/overlay/vendor"; install >/dev/null; on $A/bin/addon start >/dev/null
out=$(on $A/bin/waydroid-autoconfig --wait 5 || true); ok "where the assistant cannot be hidden, the rest is done all the same" 'has "LineageSetupWizard cannot be hidden" && has "with VNDK 30"'

fresh; on $A/bin/addon start >/dev/null || true; install >/dev/null; echo x >>"$(ls -d "$R$A"/tools/d275*/ | head -1)helpers/run.py"
out=$(on $A/bin/addon start || true); ok "a damaged copy is not used" 'has "is damaged" && ! on test -e /usr/lib/waydroid/tools/helpers/systemd.py'

fi; if part 4; then # what a new Android starts with, and refusals
fresh; install >/dev/null; on $A/bin/addon start >/dev/null
cat >"$R/tmp/prop.py" <<'END'
import sys, types
sys.path.insert(0, "/usr/lib/waydroid")
import tools
from tools.helpers import images
open("/tmp/waydroid_base.prop", "w").write("ro.a=b\npersist.sys.timezone=Asia/Tokyo\n" if sys.argv[3:] else "ro.a=b\n")
cfg = dict(tools.config.session_defaults, user_name="u", user_id="1", group_id="1", waydroid_data="/d", background_start="false",
           lcd_density="0", lang=sys.argv[1], timezone=sys.argv[2])
images.make_prop(types.SimpleNamespace(work="/tmp"), cfg, "/tmp/out.prop")
print(" ".join(l.strip() for l in open("/tmp/out.prop") if l.startswith("persist.")) or "none")
END
prop() { on /usr/bin/python3 -B /tmp/prop.py "$@"; }
ok "language and time zone" '[ "$(prop de_DE.UTF-8 Europe/Berlin)" = "persist.sys.locale=de-DE persist.sys.timezone=Europe/Berlin" ]'
ok "a script, a language alone, none" '[ "$(prop sr_RS@latin Etc/GMT+5; prop eo.UTF-8 UTC; prop C.UTF-8 "")" = "persist.sys.locale=sr-Latn-RS persist.sys.timezone=Etc/GMT+5
persist.sys.locale=eo persist.sys.timezone=UTC
none" ]'
ok "nothing else gets in, and waydroid.cfg wins" '[ "$(prop "en_US
ro.x=1" "../x y"; prop en_US Europe/Berlin cfg)" = "none
persist.sys.timezone=Asia/Tokyo persist.sys.locale=en-US" ]'
printf 'no state to restore the minimized window' >>"$R/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1"
ok "with the graphics addon's Lomiri, a window per app" '[ "$(prop C "")" = "persist.waydroid.multi_windows=true persist.waydroid.task_streams=true" ]'
out=$(install); ok "and the installer says so" 'has "App windows: from the first start on"'
fresh; before=$(state)
refuses() { local what=$1; shift; out=$(install 2>&1) && r=0 || r=1; ok "refuses: $what" '[ $r = 1 ] && has "Not installed" && has "'"$1"'" && [ "$(state)" = "$before" ]'; }
printf '#!/bin/sh\nprintf "Session:\\tRUNNING\\n"\n' >"$R/tmp/w"; chmod 755 "$R/tmp/w"; mv "$R/usr/bin/waydroid" "$R/usr/bin/waydroid.real"; cp "$R/tmp/w" "$R/usr/bin/waydroid"
refuses "Android is running" "waydroid session stop"; mv "$R/usr/bin/waydroid.real" "$R/usr/bin/waydroid"
: >"$R/usr/libexec/waydroid-autoconfig"; refuses "a system that has it built in" "built in already"; rm "$R/usr/libexec/waydroid-autoconfig"
echo "[Unit]" >"$R/etc/systemd/system/ut-android-addon.service"; before=$(state); refuses "somebody else's unit" "not from this addon"
rm "$R/etc/systemd/system/ut-android-addon.service"; before=$(state)
umount "$R/addon"; cp -r "$ADDON/." "$R/addon/"; echo x >>"$R/addon/bin/addon"; refuses "a damaged download" "damaged"
fi; if part 5 && [ -d "${5:-/none}" ]; then # the images, from their address, by Ubuntu Touch's own Waydroid
fresh; umount "$R/var/lib/waydroid/images"; mkdir -p "$R/srv/channel"; mount --bind "$5" "$R/srv/channel"
cat >"$R/tmp/init.py" <<'END'
# What `waydroid init -c -v` does, but for binder and the container, which are not here
import logging, subprocess, sys, time
logging.verbose = logging.debug  # as Waydroid sets up its log
sys.path.insert(0, "/usr/lib/waydroid")
import tools
from tools import helpers
from tools.actions import initializer
arch, vndk, get = sys.argv[1], sys.argv[2], len(sys.argv) > 3
server = subprocess.Popen([sys.executable, "-m", "http.server", "-b", "127.0.0.1", "-d", "/srv/channel", "8765"], stderr=subprocess.DEVNULL)
time.sleep(3)
def binder(args): args.BINDER_DRIVER = args.VNDBINDER_DRIVER = args.HWBINDER_DRIVER = "none"
helpers.drivers.setupBinderNodes = binder
helpers.arch.host = lambda: arch
helpers.props.host_get = lambda args, name: {"ro.vndk.version": vndk, "ro.product.device": "Spacewar"}.get(name, "")
base = "http://127.0.0.1:8765/"
sys.argv = ["waydroid", "init", "-f", "-c", base + "system", "-v", base + "vendor"]
args = helpers.arguments()
tools.prep_args(args)
try:
    assert initializer.setup_config(args)
    print("asks for", args.system_ota[len(base):], args.vendor_ota[len(base):])
    if get:
        helpers.images.get(args)
except ValueError as e:
    print("ERROR", e)
finally:
    server.kill()
END
out=$(on /usr/bin/python3 -B /tmp/init.py arm64 30 get || true)
ok "waydroid init gets this phone's images" 'has "waydroid_arm64/VANILLA.json vendor/waydroid_arm64/HALIUM_11.json" && (cd "$R/var/lib/waydroid/images" && [ ! "$PWD" -ef "$IMAGES" ] && sha256sum -c "$IMAGES/SHA256SUMS") || { echo "$out"; false; }'
out=$(on /usr/bin/python3 -B /tmp/init.py arm64_only 36 || true); ok "and the Ace 5's" 'has "waydroid_arm64_only/VANILLA.json vendor/waydroid_arm64_only/HALIUM_16.json" || { echo "$out"; false; }'
out=$(on /usr/bin/python3 -B /tmp/init.py arm64 33 || true); ok "nothing for a vendor without libraries" 'has "ERROR Failed to get vendor OTA channel"'
fi
echo "$n checks"; [ $bad = 0 ] && echo "all passed" || { echo "SOME FAILED"; exit 1; }
