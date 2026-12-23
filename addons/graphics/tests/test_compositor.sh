#!/bin/bash
# The graphics addon's display libraries in a real Ubuntu Touch system, on the build computer: UBports' root
# filesystem, emulated, in a throwaway Docker container, as in test_package.sh. Boots are played: the
# unit's program is run and /run emptied. It shows that the right files are put in the right place, that
# they load with that system's libraries, and that failed boots switch them off. Not that they draw.
#
# Usage: [PART=1|2|3|4] addons/graphics/tests/test_compositor.sh ADDON ROOTFS
#   PART runs one of the four parts only, so that they can run at the same time
set -euo pipefail
if [ "${1:-}" != inside ]; then
	docker build -q -t ut-graphics-screen "$(dirname "$0")/screen" >/dev/null
	exec docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
		--tmpfs /w:exec,size=4g -v "$(realpath "$0"):/test.sh:ro" -v "$(realpath "$1"):/in/1:ro" \
		-v "$(realpath "$2"):/in/2:ro" ${PART:+-e PART="$PART"} ut-graphics-screen bash /test.sh inside
fi
R=/w/r A=/userdata/ut-graphics-addon L=/usr/lib/aarch64-linux-gnu
mkdir /w/{up,work,r}
mount -t overlay -o "lowerdir=/in/2,upperdir=/w/up,workdir=/w/work" overlay "$R"
K=$R/sys/class/kgsl/kgsl-3d0
mkdir -p "$R"/{proc,dev,run/user/32011,userdata,home/phablet,addon} "$K/devfreq"
mount -t proc proc "$R/proc"; mount --rbind /dev "$R/dev"; mount --bind /in/1 "$R/addon"
chown 32011:32011 "$R/home/phablet" "$R/run/user/32011"; chmod 1777 "$R/tmp"
: >"$R/dev/kgsl-3d0"; chmod 666 "$R/dev/kgsl-3d0"; echo "Adreno619v1" >"$K/gpu_model"; echo 100 >"$K/devfreq/mod_percent"
mv "$R/usr/bin/systemctl" "$R/usr/bin/systemctl.real"
cat >"$R/usr/bin/systemctl" <<'END'
#!/bin/sh
case " $* " in *" enable "* | *" disable "*)
	n=; for a; do [ "$a" = --now ] || n="$n $a"; done
	SYSTEMD_OFFLINE=1 exec systemctl.real $n ;;
esac
END
cat >"$R/usr/bin/gdbus" <<'END'
#!/bin/sh
cat /tmp/greeter
END
chmod 755 "$R"/usr/bin/{systemctl,gdbus}; echo "(<true>,)" >"$R/tmp/greeter"
on() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root UT_GRAPHICS_WAIT=0.2 QEMU_UNAME=5.4.233 "$@" 2>&1; }
install() { on /bin/sh /addon/install.sh "$@"; }
down() { local p; for p in $(awk -v r="$R/" 'index($5, r "usr/") == 1 || index($5, r "etc/") == 1 { print $5 }' /proc/self/mountinfo); do umount "$p" 2>/dev/null || true; done; rm -rf "$R/run/ut-graphics-addon"; }
boot() { down; out=$(on $A/bin/compositor start); }
unlock() { echo "(<false>,)" >"$R/tmp/greeter"; out=$(on /usr/bin/timeout 20 $A/bin/compositor watch); echo "(<true>,)" >"$R/tmp/greeter"; }
tries() { cat "$R$A/state/tries"; }
sum() { on /usr/bin/sha256sum "$1" | cut -c1-64; }
in_place() { # each file of the sets named shows its copy; of the others, the system's own
	local set name stock new path
	for set in "$R$A"/compositor/sets/*; do
		name=${set##*/}; name=${name%%.*}
		while read -r stock new path; do
			case " $* " in *" $name "*) [ "$(sum "$path")" = "$new" ] ;; *) [ "$(sum "$path")" != "$new" ] ;; esac || return 1
		done <"$set"
	done
}
ALL="mir-android2-platform mir1 qtmir qtubuntu lomiri-system-settings"
state() { (cd "$R" && find etc/systemd userdata home/phablet ! -path '*/.cache*' ! -path '*/state*' -printf '%p %y %m %U %l\n') | LC_ALL=C sort; }
n=0 bad=0
ok() { n=$((n + 1)); if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; echo "$out" | sed 's/^/     | /'; bad=1; fi; }
has() { grep -qF -- "$1" <<<"$out"; }
part() { [ -z "${PART:-}" ] || [ "$PART" = "$1" ]; }
# Every symbol of a file looked up in this system's libraries, as when it is loaded
undefined() { local f; for f in "$@"; do echo "$f"; on /usr/bin/env LD_TRACE_LOADED_OBJECTS=1 LD_WARN=yes LD_BIND_NOW=1 /lib/ld-linux-aarch64.so.1 "$f" | grep -E "undefined symbol|not found" || true; done; }

before=$(state)
if part 1; then # installing, a boot, the files
out=$(install); ok "not without being asked for" '! has "Display libraries" && [ ! -e "$R$A/compositor" ] && [ ! -e "$R/etc/systemd/system/ut-graphics-addon.service" ]'
out=$(on $A/bin/compositor status); ok "and says so" 'has "not installed (install.sh --compositor)"'
out=$(install --check --compositor); ok "--check: all five fit this release" '[ "$(grep -c "fits this system" <<<"$out")" = 5 ] && has "Nothing was written" && [ ! -e "$R$A/compositor" ]'
out=$(install --compositor); ok "installed, for the next boot" 'has "used from the next boot on" && in_place'
ok "at boot" '[ -L "$R/etc/systemd/system/multi-user.target.wants/ut-graphics-addon.service" ] && [ -L "$R/etc/systemd/system/multi-user.target.wants/ut-graphics-addon-watch.service" ]'
out=$(on systemd-analyze verify --recursive-errors=no /etc/systemd/system/ut-graphics-addon.service /etc/systemd/system/ut-graphics-addon-watch.service || true); ok "systemd accepts the units" '! grep -q "ut-graphics-addon" <<<"$out"'
out=$(on $A/bin/compositor status); ok "status before that boot" 'has "on from the next boot"'
FILES=$(cat "$R$A"/compositor/sets/* | cut -d' ' -f3 | grep '\.so')
sed 's/_ZN3mir6Server/_ZN3mIr6Server/g' "$R$L/libqt5mir1server.so.1" >"$R/tmp/spoilt.so"
out=$(undefined /tmp/spoilt.so); ok "a missing symbol would be noticed" 'has "undefined symbol: _ZN3mIr6Server"'
stock=$(undefined $FILES)
boot; ok "a boot: all five in use" '[ "$(grep -c ": in use" <<<"$out")" = 5 ] && in_place $ALL'
out=$(diff <(echo "$stock") <(undefined $FILES) || true); ok "no symbol missing that the system's own files have" '[ -z "$out" ]'
echo "$stock" | sed 's/^/     | /'
ok "the Adreno 619's governor" '[ "$(cat "$K/devfreq/mod_percent")" = 200 ]'
out=$(on $A/bin/compositor start); ok "not twice in one boot" 'has "already started"'
out=$(on $A/bin/compositor status); ok "status" 'has "compositor: on" && [ "$(grep -c ": in use" <<<"$out")" = 5 ]'
out=$(install); ok "an update keeps them, also while in use" '[ -d "$R$A/compositor" ] && [ "$(sum $L/libmir1server.so.53)" = "$(cat /in/1/compositor/sets/mir1.* | cut -d" " -f2)" ]'
boot; ok "and after a boot" 'in_place $ALL'
out=$(on /bin/sh $A/bin/uninstall); ok "uninstalled while in use: the system's own files show" 'has "is gone" && [ "$(sum $L/libmir1server.so.53)" = "$(sha256sum </in/2$L/libmir1server.so.53 | cut -c1-64)" ] && [ "$(sum $L/libqt5mir1server.so.1)" = "$(sha256sum </in/2$L/libqt5mir1server.so.1 | cut -c1-64)" ]'
out=$(diff <(echo "$before") <(state | grep -v "^home/phablet/.local") || true); ok "nothing left" '[ -z "$out" ]'
fi

if part 2; then # failed boots
down; install --compositor >/dev/null; echo "Adreno750v2" >"$K/gpu_model"; echo 100 >"$K/devfreq/mod_percent"
boot; ok "a boot counts as not proven yet" '[ "$(tries)" = 1 ] && in_place $ALL'
ok "an Adreno 750's governor is left alone" '[ "$(cat "$K/devfreq/mod_percent")" = 100 ]'
on /usr/bin/timeout 3 $A/bin/compositor watch >/dev/null || true; out=$(tries); ok "shut down in order while locked: does not count" '[ "$out" = 0 ]'
boot; out=$(on /usr/bin/env UT_GRAPHICS_WAIT=0 UT_GRAPHICS_LONG_WAIT=100 /usr/bin/timeout 30 $A/bin/compositor watch & sleep 20; cat /proc/[0-9]*/cmdline 2>/dev/null | tr "\0" "\n" | grep -xc "[1]00"); ok "locked for long: it asks rarely" '[ "$out" = 1 ]'; wait
boot; unlock; ok "unlocked: proven" 'has "was unlocked" && [ "$(tries)" = 0 ]'
boot; boot; ok "two boots without that: still in use in the second" '[ "$(tries)" = 2 ] && in_place $ALL'
boot; ok "the third boot: the system's own files" 'has "off: the last 2 boots" && in_place'
boot; ok "and it stays off" 'has "off: the last 2 boots" && in_place'
out=$(on $A/bin/compositor status); ok "status says why" 'has "off: the last 2 boots with it ended without the phone being unlocked"'
on $A/bin/compositor on >/dev/null; boot; ok "switched on again" 'in_place $ALL'
boot; boot; install >/dev/null; boot; ok "a new version gets a new try" 'in_place $ALL'
on $A/bin/compositor off >/dev/null; install >/dev/null; boot; ok "off by hand stays off after an update" 'has "off: switched off by hand" && in_place'
out=$(install --no-compositor); ok "--no-compositor takes them off" '[ ! -e "$R$A/compositor" ] && [ -z "$(find "$R/etc/systemd" -name "ut-graphics*")" ]'
fi

if part 3; then # other systems, damage
down; echo "[Unit]" >"$R/etc/systemd/system/ut-graphics-addon.service"
out=$(install --compositor || true); ok "somebody else's unit: refused" 'has "not from this addon" && [ ! -e "$R$A" ]'; rm "$R/etc/systemd/system/ut-graphics-addon.service"
install --compositor >/dev/null
echo x >>"$R$L/libqt5mir1server.so.1"; boot; ok "one file of qtmir is a newer one: none of qtmir's, but the rest" 'has "another version" && in_place mir-android2-platform mir1 qtubuntu lomiri-system-settings'
out=$(on $A/bin/compositor status); ok "status says so" 'has "qtmir: the system'"'"'s own now (/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1 is another version"'
rm "$R$L/libqt5mir1server.so.1"; down; boot; ok "a file that is gone" 'has "is not on this system"'
f=$(awk '/libmir1server/ { print $2 }' "$R$A"/compositor/sets/mir1.*); echo x >>"$R$A/compositor/files/$f"; on $A/bin/compositor on >/dev/null; boot; ok "a damaged copy" 'has "mir1: the system'"'"'s own (its copy of" && in_place mir-android2-platform qtubuntu lomiri-system-settings'
down; for f in "$R$L"/mir1/server-platform/graphics-android2.so.16 "$R$L"/qt{5,6}/plugins/platforms/libqpa-ubuntumirclient.so; do echo x >>"$f"; done
on $A/bin/compositor on >/dev/null; boot; ok "a system it fits nowhere: nothing used, no boot counted" '! has "in use" && [ "$(tries)" = 0 ]'
fi
if part 4; then # X11 programs on the GPU
down; again() { on $A/bin/compositor on >/dev/null; boot; } # as if unlocked
out=$(install --check --compositor); ok "not named without being asked for" '! has x11'
out=$(install --check --x11); ok "--check --x11: it fits" 'has "x11: the system'"'"'s own now (fits this system)" && has "Nothing was written"'
install --compositor >/dev/null; out=$(ls "$R$A/compositor/sets" "$R$A/compositor/files"; cat "$R$A"/compositor/sets/* | cut -d" " -f2); ok "without it: none of its files" '! has "x11." && [ -z "$(sort <<<"$out" | grep -x "[0-9a-f]\{64\}" | uniq -u)" ]'
install --x11 >/dev/null; boot; ok "a boot: x11 in place of mir1 and qtmir" 'has "x11: in use" && ! has "mir1:" && ! has "qtmir:" && in_place mir-android2-platform x11 qtubuntu lomiri-system-settings'
ok "it has seven files" '[ "$(cat "$R$A"/compositor/sets/x11.* | wc -l)" = 7 ]'
out=$(on $A/bin/compositor status); ok "status" 'has "x11: in use" && ! has "mir1:"'
FILES=$(cut -d' ' -f3 "$R$A"/compositor/sets/x11.* | grep '\.so\|bin/Xwayland')
x11=$(undefined $FILES); down; out=$(diff <(undefined $FILES) <(echo "$x11") || true); ok "no symbol missing" '[ -z "$out" ]'; again
out=$(on python3 -I -c 'import ctypes; print(ctypes.CDLL("libmir1server.so.53").mir_xwayland_set_shell_orientation)' || true); ok "Mir takes the orientation" 'has "_FuncPtr object"'
ok "from qtmir, and that from Lomiri" 'grep -q mir_xwayland_set_shell_orientation "$R$L/libqt5mir1server.so.1" && grep -q shellOrientationAngle "$R$L/libqt5mir1server.so.1" && grep -q "property: \"shellOrientationAngle\"" "$R/usr/share/lomiri/Shell.qml"'
out=$(on /bin/sh -c '. /etc/profile.d/qtwebengine-gpu.sh; echo "$QTWEBENGINE_CHROMIUM_FLAGS"'); ok "browsers stay off the X server" 'has "--display=none" && has "--enable-gpu-rasterization"'

# The start script, with and without a word of the device's, then the server, on a Wayland screen
printf '#!/bin/sh\n[ -e /tmp/shm ] && cat /tmp/shm\n' >"$R/tmp/device-info"; chmod 755 "$R/tmp/device-info"; rm -f "$R/system"; mkdir "$R/system"; : >"$R/system/build.prop"
mount --bind "$R/tmp/device-info" "$R/usr/bin/device-info"
args() { sed 's|^exec /usr/bin/Xwayland|echo|' "$R/usr/libexec/Xwayland.lomiri" >"$R/tmp/w"; out=$(on /bin/bash /tmp/w -rootless :0); }
args; ok "on a Halium phone: no -shm" 'has "-rootless :0" && ! has -shm'
echo true >"$R/tmp/shm"; args; ok "unless the device asks for it" 'has "-rootless :0 -shm"'; rm "$R/tmp/shm"
mkdir -p "$R/tmp/.X11-unix" /tmp/.X11-unix; mount --bind "$R/tmp/.X11-unix" /tmp/.X11-unix
export XDG_RUNTIME_DIR=$R/run/x; mkdir -m 700 "$XDG_RUNTIME_DIR"
TLS=$(sed -n "s/^DefaultEnvironment=//p" "$R/etc/systemd/user.conf.d/lxc-android-config.conf") # room for libhybris, as Lomiri has it
weston --backend=headless --socket=wl --width=800 --height=600 >"$R/tmp/weston.log" 2>&1 & WESTON=$!; sleep 2
on /usr/bin/env XDG_RUNTIME_DIR=/run/x WAYLAND_DISPLAY=wl "$TLS" /usr/libexec/Xwayland.lomiri :8 -geometry 800x600 >"$R/tmp/x.log" & XW=$!
export DISPLAY=:8; for i in $(seq 40); do xdpyinfo >/dev/null 2>&1 && break; sleep 0.5; done
xlogo -geometry 200x200+100+100 2>/dev/null & sleep 3
out=$(xdpyinfo 2>&1; xwininfo -root -tree; tail -n 5 "$R/tmp/x.log"); ok "the server starts with this system's libraries, and a program draws" 'has "release number:" && has "xlogo" && has "Present"'
out=$(xwd -root -silent 2>&1 | tail -c 100000 | od -An -tx1 | tr " " "\n" | sort | uniq -c | sort -rn | head -n 3); ok "in more than one colour" '[ "$(grep -c . <<<"$out")" -ge 3 ]'
kill $WESTON; for i in $(seq 40); do kill -0 $XW 2>/dev/null || break; sleep 0.2; done; umount "$R/usr/bin/device-info"

down; echo "//" >>"$R/usr/share/lomiri/Shell.qml"; again; ok "a newer Shell.qml: none of x11, but mir1 and qtmir" 'has "Shell.qml is another version" && has "mir1: in use" && has "qtmir: in use" && in_place mir-android2-platform mir1 qtmir qtubuntu lomiri-system-settings'
again; install --no-x11 >/dev/null; on $A/bin/compositor on >/dev/null; boot; ok "--no-x11: taken off again, the rest stays" '[ ! -e "$R$A"/compositor/sets/x11.* ] && has "mir1: in use" && ! has x11'
cp "/in/2/usr/share/lomiri/Shell.qml" "$R/usr/share/lomiri/"; down; install --x11 >/dev/null; again; out=$(install); ok "an update keeps it" '[ -e "$(echo "$R$A"/compositor/sets/x11.*)" ]'
out=$(on /bin/sh $A/bin/uninstall); ok "uninstalled while in use: the system's own files" 'has "is gone" && ! grep -q "$R/\(usr\|etc\)/.*ut-graphics" /proc/self/mountinfo && cmp -s "$R/usr/bin/Xwayland" /in/2/usr/bin/Xwayland && cmp -s "$R/etc/profile.d/qtwebengine-gpu.sh" /in/2/etc/profile.d/qtwebengine-gpu.sh'
fi
down
echo "$n checks"; [ $bad = 0 ] && echo "all passed" || { echo "SOME FAILED"; exit 1; }
