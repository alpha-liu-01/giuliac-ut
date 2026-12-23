#!/bin/bash
# The graphics addon's refresh rate in a real Ubuntu Touch system, on the build computer, as in
# test_compositor.sh: that system's own D-Bus daemon, Python, Qt and System Settings page, emulated. Only the
# composer is played, by fake_gbinder.py in place of python3-gbinder. It shows that the service, the
# slider and the way between them work, not that a panel changes.
#
# Usage: [PART=1|2|3] [SHOT=FOLDER] addons/graphics/tests/test_rate.sh ADDON ROOTFS
#   PART   one of the three parts only, so that they can run at the same time
#   SHOT   part 3 leaves a picture of the page there
set -euo pipefail
if [ "${1:-}" != inside ]; then
	docker build -q -t ut-graphics-screen "$(dirname "$0")/screen" >/dev/null
	exec docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
		--tmpfs /w:exec,size=4g -v "$(dirname "$(realpath "$0")"):/t:ro" -v "$(realpath "$1"):/in/1:ro" \
		-v "$(realpath "$2"):/in/2:ro" ${SHOT:+-v "$(realpath "$SHOT"):/shot"} ${PART:+-e PART="$PART"} \
		ut-graphics-screen bash /t/test_rate.sh inside
fi
R=/w/r A=/userdata/ut-graphics-addon NAME=io.github.alphaliu01.utgraphics.Display1
OBJ=/${NAME//./\/} PAGE=/usr/share/lomiri-system-settings/qml-plugins/brightness/PageComponent.qml
mkdir /w/{up,work,r}
mount -t overlay -o "lowerdir=/in/2,upperdir=/w/up,workdir=/w/work" overlay "$R"
mkdir -p -m 755 "$R"/{proc,dev,run/user/32011,run/dbus,userdata,home/phablet,addon,sys/class/kgsl/kgsl-3d0}
mount -t proc proc "$R/proc"; mount --rbind /dev "$R/dev"; mount --bind /in/1 "$R/addon"
chown 32011:32011 "$R/home/phablet" "$R/run/user/32011"; chmod 1777 "$R/tmp"; chmod 700 "$R/run/user/32011"
: >"$R/dev/kgsl-3d0"; chmod 666 "$R/dev/kgsl-3d0"; echo "Adreno750v2" >"$R/sys/class/kgsl/kgsl-3d0/gpu_model"
mv "$R/usr/bin/systemctl" "$R/usr/bin/systemctl.real"
cat >"$R/usr/bin/systemctl" <<'X'
#!/bin/sh
case " $* " in
*" --now "*rate.service* | *" stop "*rate.service*) echo stop >>/tmp/stopped; /userdata/ut-graphics-addon/bin/compositor bus-off ;;
esac
case " $* " in *" enable "* | *" disable "*)
	n=; for a; do [ "$a" = --now ] || n="$n $a"; done
	SYSTEMD_OFFLINE=1 exec systemctl.real $n ;;
esac
X
chmod 755 "$R/usr/bin/systemctl"
REAL=$(echo "$R"/usr/lib/python3/dist-packages/gbinder.*.so)
fake() { mv "$REAL" "$R/tmp/real.so"; cp /t/fake_gbinder.py "$R/usr/lib/python3/dist-packages/gbinder.py"; }
real() { mv "$R/tmp/real.so" "$REAL"; rm "$R/usr/lib/python3/dist-packages/gbinder.py"; }
on() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root PYTHONDONTWRITEBYTECODE=1 UT_GRAPHICS_RATE_WAITS="${WAITS:-1}" QEMU_UNAME=6.1.118 "$@" 2>&1; }
user() { on /usr/sbin/runuser -u phablet -- "$@"; }
install() { on /bin/sh /addon/install.sh "$@"; }
off() { local p; for p in $(awk -v r="$R/usr/" 'index($5, r) == 1 { print $5 }' /proc/self/mountinfo); do umount "$p"; done; rm -rf "$R"/run/ut-graphics-addon/{started,active,rate}; }
boot() { off; out=$(on $A/bin/compositor start); }
panel() { echo "$1" >"$R/tmp/fake.json"; echo "${2:-0}" >"$R/tmp/fake.active"; chmod 666 "$R"/tmp/fake.*; : >"$R/tmp/fake.log"; rm -f "$R/tmp/fake.dead"; }
serve() { # until it is on the bus, or has ended
	: >"$R/tmp/serve.log"
	on $A/bin/refresh-rate serve >"$R/tmp/serve.log" & SERVE=$!
	local i; for i in $(seq 100); do
		grep -q "^ready" "$R/tmp/serve.log" && return 0
		kill -0 $SERVE 2>/dev/null || return 0
		sleep 0.3
	done
}
ended() { local i; for i in $(seq 100); do kill -0 $SERVE 2>/dev/null || { wait $SERVE && rc=0 || rc=$?; return 0; }; sleep 0.2; done; return 1; }
get() { user busctl --system get-property $NAME "$OBJ" $NAME "$1" || true; }
set_() { user busctl --system call $NAME "$OBJ" $NAME SetRefreshRate u "$1" || true; }
fakelog() { tr '\n' ' ' <"$R/tmp/fake.log"; }
sum() { sha256sum <"$1" | cut -c1-64; }
n=0 bad=0 out=
ok() { n=$((n + 1)); if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; { echo "$out"; tail -5 "$R/tmp/serve.log" 2>/dev/null; } | sed 's/^/     | /'; bad=1; fi; }
has() { grep -qF -- "$1" <<<"$out"; }
part() { [ -z "${PART:-}" ] || [ "$PART" = "$1" ]; }
S="[16666666,1080,2400]" M="[11111111,1080,2400]" F="[8333333,1080,2400]"
HIDL="{\"hidl\":{\"modes\":[$S,$F,$M]}}"                        # the Phone (1)'s: 60, 120, 90
A3='[["aidl3","aidl3"]]'
ACE="{\"aidl\":{\"ways\":$A3,\"modes\":[$F,$S,$M,$F]}}"         # the Ace 5's: 120, 60, 90, and 120 again

panel "$HIDL"; fake
install --compositor >/dev/null; boot
on dbus-uuidgen --ensure >/dev/null || true
on dbus-daemon --system --nofork --nopidfile >"$R/tmp/bus.log" & BUS=$!
for i in $(seq 50); do [ -S "$R/run/dbus/system_bus_socket" ] && break; sleep 0.1; done

if part 1; then # an older vendor (HIDL), and the parts around the service
out=$(on systemd-analyze verify --recursive-errors=no /etc/systemd/system/ut-graphics-addon-rate.service || true); ok "systemd accepts the unit" '! has ut-graphics-addon'
ok "at boot: the page with the slider" 'grep -qx lomiri-system-settings "$R/run/ut-graphics-addon/active" && grep -q "ut-graphics-addon/settings/RefreshRate.qml" "$R$PAGE"'
serve; out=$(cat "$R/tmp/serve.log"); ok "without the bus rules it cannot take its name" 'ended && [ $rc != 0 ] && grep -q "AccessDenied" "$R/tmp/serve.log"'
before=$(ls "$R/etc/dbus-1/system.d")
out=$(on $A/bin/compositor bus-on; on $A/bin/compositor bus-on); ok "the bus rules: ours and all of the system's" '[ -z "$out" ] && [ "$(diff <(echo "$before") <(ls "$R/etc/dbus-1/system.d") | grep "^[<>]")" = "> $NAME.conf" ]'
out=$(on touch /etc/dbus-1/system.d/x || true); ok "and the folder is as read-only as before" 'has "Read-only"'
serve; out=$(get RefreshRates; get RefreshRate); ok "the user sees 60, 90 and 120, now 60" '[ "$out" = "au 3 60 90 120
u 60" ]'
out=$(user busctl --system introspect $NAME "$OBJ" || true); ok "busctl shows what there is" 'has SetRefreshRate && has RefreshRates'
on timeout 20 dbus-monitor --system "type='signal',interface='org.freedesktop.DBus.Properties',path='$OBJ'" >"$R/tmp/mon.log" & sleep 3
: >"$R/tmp/fake.log"; out=$(set_ 90; get RefreshRate); ok "the user sets 90: one switch, one frame asked for" '[ "$out" = "u 90" ] && [ "$(fakelog)" = "set 2 refresh " ]'
sleep 1; out=$(cat "$R/tmp/mon.log"); ok "and all are told" 'has "PropertiesChanged" && has "uint32 90"'
ok "kept" '[ "$(cat "$R$A/state/refresh-rate")" = 90 ]'
: >"$R/tmp/fake.log"; out=$(set_ 90); ok "90 again: nothing to do" '[ -z "$(fakelog)" ]'
out=$(set_ 75; get RefreshRate); ok "75 is refused" 'has "not one of the panel" && has "u 90" && [ "$(cat "$R$A/state/refresh-rate")" = 90 ]'
out=$(user busctl --system call $NAME "$OBJ" org.freedesktop.DBus.Properties Set ssv $NAME RefreshRate u 60 || true); ok "nor can it be written as a property" '[ "$(get RefreshRate)" = "u 90" ]'
out=$(on $A/bin/compositor status); ok "status names it" 'has "refresh rate: 60, 90, 120 Hz, through the vendor'"'"'s HIDL service"'
: >"$R/tmp/fake.dead"; ok "the composer ends: so does the service, for systemd to start it again" 'ended && [ $rc = 1 ]'
panel "$HIDL"; serve; out=$(get RefreshRate); ok "and then the kept rate is set" '[ "$out" = "u 90" ] && grep -q "saved rate 90 Hz: set" "$R/tmp/serve.log"'
install >/dev/null; ok "an update keeps the rate" '[ "$(cat "$R$A/state/refresh-rate")" = 90 ]'
out=$(set_ 60); ok "and the running service writes to the new folder" '[ "$(cat "$R$A/state/refresh-rate")" = 60 ]'
out=$(on /bin/sh $A/bin/uninstall); ok "uninstalled: stopped, and the system's own page and bus rules" 'has "is gone" && [ -s "$R/tmp/stopped" ] && [ "$(sum "$R$PAGE")" = "$(sum "/in/2$PAGE")" ] && [ "$(ls "$R/etc/dbus-1/system.d")" = "$before" ] && [ -z "$(find "$R/etc/systemd" -name "ut-graphics*")" ] && ! grep -q "$R/etc/dbus-1" /proc/self/mountinfo'
kill $SERVE 2>/dev/null || true
fi

if part 2; then # newer vendors (AIDL), and phones where it does not fit
on $A/bin/compositor bus-on
panel "$ACE"; serve; out=$(get RefreshRates; get RefreshRate; set_ 60; get RefreshRate; set_ 120; fakelog); ok "Android 13: 60, 90, 120; the first of two 120s" '[ "$out" = "au 3 60 90 120
u 120
u 60
set 1 refresh set 0 refresh " ]'
: >"$R/tmp/fake.log"; echo 3 >"$R/tmp/fake.active"; out=$(set_ 120); ok "in the other 120 already: left there" '[ -z "$(fakelog)" ]'
: >"$R/tmp/fake.dead"; out=$(get RefreshRate); ended; ok "the composer does not answer: an error, and the end" '[ $rc = 1 ]'
rm -f "$R$A/state/refresh-rate"
panel "{\"aidl\":{\"ways\":[[\"aidl6\",\"aidl3\"]],\"modes\":[[8333333,1440,3168],[16666666,1440,3168],[8333333,1080,2376],[16666666,1080,2376],[1000000000,1440,3168]],\"no_refresh\":1}}" 2
serve; out=$(get RefreshRates; set_ 60; get RefreshRate; fakelog); ok "Android 16, two resolutions, a 1 Hz mode, no frame on request: stays at its resolution" '[ "$out" = "au 2 60 120
u 60
set 3 refresh " ]'
: >"$R/tmp/fake.dead"; ended; rm -f "$R$A/state/refresh-rate"
panel "{\"stuck\":1,\"aidl\":{\"ways\":[[null,null]],\"modes\":[$S,$F]}}"; serve; out=$(set_ 120; get RefreshRate); ok "a panel that does not follow: said, and not kept" 'has "stays at 60 Hz" && has "u 60" && [ ! -e "$R$A/state/refresh-rate" ]'
: >"$R/tmp/fake.dead"; ended
panel "{\"aidl\":{\"ways\":[],\"hangs\":[[\"aidl3\",\"aidl3\"]],\"modes\":[]},\"hidl\":{\"modes\":[$S,$F]}}"; serve; out=$(cat "$R/tmp/serve.log"); ok "a way that hangs: the next one" 'has "android-11-13-14 hangs" && has "hidl answers" && has ready'
: >"$R/tmp/fake.dead"; ended
panel "{}"; serve; ended; out=$(get RefreshRates; on $A/bin/compositor status); ok "no such service: it ends well, and has no name" '[ $rc = 0 ] && ! has "au " && has "has no service to change it"'
real; serve; ended; out=$(cat "$R/tmp/serve.log"); ok "the real python3-gbinder, without a binder device: the same" '[ $rc = 0 ] && has "no refresh rate slider"'; fake
gate() { on /usr/bin/grep -qx lomiri-system-settings /run/ut-graphics-addon/active; }
gate && ok "the unit's condition holds" true
echo 90 >"$R$A/state/refresh-rate"; on $A/bin/compositor on >/dev/null; boot; ok "in use again: the rate is still there" '[ -e "$R$A/state/refresh-rate" ]'
boot; boot; ok "after two failed boots: no page, and no rate that may be the reason" 'has "off: the last 2 boots" && [ ! -e "$R$A/state/refresh-rate" ] && [ "$(sum "$R$PAGE")" = "$(sum "/in/2$PAGE")" ] && ! gate'
on $A/bin/compositor on >/dev/null; off; echo x >>"$R/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16"; boot; ok "Mir's own platform library: no slider, it would not follow" 'has "lomiri-system-settings: the system'"'"'s own (it needs mir-android2-platform)" && ! gate'
off; cp "/in/2/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16" "$R/usr/lib/aarch64-linux-gnu/mir1/server-platform/"; echo "//" >>"$R$PAGE"; boot; ok "a newer page: that one, the rest in use" 'has "PageComponent.qml is another version" && has "mir1: in use" && ! gate'
fi

if part 3; then # the page itself, as the user, on a screen in memory, drawn by Mesa on the processor
on $A/bin/compositor bus-on; serve
mkdir -p "$R/tmp/.X11-unix" /tmp/.X11-unix; mount --bind "$R/tmp/.X11-unix" /tmp/.X11-unix
export DISPLAY=:7; Xvfb :7 -screen 0 400x760x24 >/dev/null 2>&1 & X=$!
cp /t/slider.qml "$R/tmp/"
# The page's own plugin loads libhybris, which wants room in the first thread's storage: a session has this
page() {
	rm -f "$R"/tmp/slider.{end,log}
	user timeout 80 env XDG_RUNTIME_DIR=/run/user/32011 HOME=/home/phablet DISPLAY=:7 GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 \
		QT_SELECT=qt5 QT_QPA_PLATFORM=xcb LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=softpipe __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json \
		QML2_IMPORT_PATH=/usr/lib/aarch64-linux-gnu/lomiri-system-settings/private:/usr/share/lomiri-system-settings/qml-plugins \
		qmlscene /tmp/slider.qml >"$R/tmp/slider.log" & PAGE_PID=$!
}
shows() { local i; for i in $(seq 60); do out=$(grep "^qml: " "$R/tmp/slider.log" | grep -v page | tail -n 1); has "$1" && return 0; sleep 0.5; done; return 1; }
end() { : >"$R/tmp/slider.end"; wait $PAGE_PID || true; out=$(cat "$R/tmp/slider.log"); }
drag() { # to a part of the slider's length, in percent, in steps as a finger
	local a b y x; read -r a b y < <(sed -n 's/.*; from \([0-9]*\) to \([0-9]*\) in line \([0-9]*\)$/\1 \2 \3/p' <<<"$out")
	xdotool mousemove $((a + (b - a) * $1 / 100)) "$y"; sleep 0.3; xdotool mousedown 1; sleep 0.3
	for x in $(seq $1 $((($2 - $1) / 5)) $2); do xdotool mousemove $((a + (b - a) * x / 100)) "$y"; sleep 0.2; done
	xdotool mouseup 1
}
page; ok "the slider is there: 60 to 120, at 60" 'shows "60 to 120, at 60, text 60 Hz"'
drag 4 60; ok "pulled past the middle and let go: the slider goes to 90" 'shows "at 90, text 90 Hz"'
out=$(get RefreshRate; fakelog); ok "and so did the panel, once" '[ "$out" = "u 90
set 2 refresh " ]'
end; [ ! -d /shot ] || cp "$R/tmp/slider.png" /shot/
page; ok "opened again: at 90" 'shows "at 90, text 90 Hz"'
: >"$R/tmp/fake.dead"; ended; drag 50 100; sleep 2; end; ok "the service is gone while the page is open: no crash" 'has "refresh rate: " && ! grep -qi "segmentation\|TypeError" <<<"$out"'
page; ok "without the service: the page, no slider" 'shows "no slider" && grep -q "page ready" "$R/tmp/slider.log"'
end; kill $X
fi
kill $BUS 2>/dev/null || true; off
echo "$n checks"; [ $bad = 0 ] && echo "all passed" || { echo "SOME FAILED"; exit 1; }
