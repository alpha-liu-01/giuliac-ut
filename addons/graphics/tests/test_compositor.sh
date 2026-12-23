#!/bin/bash
# The graphics addon's display libraries in a real Ubuntu Touch system, on the build computer: UBports' root
# filesystem, emulated, in a throwaway Docker container, as in test_package.sh. Boots are played: the
# unit's program is run and /run emptied. It shows that the right files are put in the right place, that
# they load with that system's libraries, and that failed boots switch them off. Not that they draw.
#
# Usage: [PART=1|2|3] addons/graphics/tests/test_compositor.sh ADDON ROOTFS
#   PART runs one of the three parts only, so that they can run at the same time
set -euo pipefail
if [ "${1:-}" != inside ]; then
	exec docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
		--tmpfs /w:exec,size=4g -v "$(realpath "$0"):/test.sh:ro" -v "$(realpath "$1"):/in/1:ro" \
		-v "$(realpath "$2"):/in/2:ro" ${PART:+-e PART="$PART"} debian:trixie bash /test.sh inside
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
down() { local p; for p in $(awk -v r="$R$L" 'index($5, r) == 1 { print $5 }' /proc/self/mountinfo); do umount "$p" 2>/dev/null || true; done; rm -rf "$R/run/ut-graphics-addon"; }
boot() { down; out=$(on $A/bin/compositor start); }
unlock() { echo "(<false>,)" >"$R/tmp/greeter"; out=$(on /usr/bin/timeout 20 $A/bin/compositor watch); echo "(<true>,)" >"$R/tmp/greeter"; }
tries() { cat "$R$A/state/tries"; }
sum() { on /usr/bin/sha256sum "$1" | cut -c1-64; }
in_place() { # each file of the sets named shows its copy; of the others, the system's own
	local set name stock new path
	for set in "$R$A"/compositor/sets/*; do
		name=${set##*/}; name=${name%.*}
		while read -r stock new path; do
			case " $* " in *" $name "*) [ "$(sum "$path")" = "$new" ] ;; *) [ "$(sum "$path")" != "$new" ] ;; esac || return 1
		done <"$set"
	done
}
ALL="mir-android2-platform mir1 qtmir qtubuntu"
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
out=$(install --check --compositor); ok "--check: all four fit this release" '[ "$(grep -c "fits this system" <<<"$out")" = 4 ] && has "Nothing was written" && [ ! -e "$R$A/compositor" ]'
out=$(install --compositor); ok "installed, for the next boot" 'has "used from the next boot on" && in_place'
ok "at boot" '[ -L "$R/etc/systemd/system/multi-user.target.wants/ut-graphics-addon.service" ] && [ -L "$R/etc/systemd/system/multi-user.target.wants/ut-graphics-addon-watch.service" ]'
out=$(on systemd-analyze verify --recursive-errors=no /etc/systemd/system/ut-graphics-addon.service /etc/systemd/system/ut-graphics-addon-watch.service || true); ok "systemd accepts the units" '! grep -q "ut-graphics-addon" <<<"$out"'
out=$(on $A/bin/compositor status); ok "status before that boot" 'has "on from the next boot"'
FILES=$(cat "$R$A"/compositor/sets/* | cut -d' ' -f3)
sed 's/_ZN3mir6Server/_ZN3mIr6Server/g' "$R$L/libqt5mir1server.so.1" >"$R/tmp/spoilt.so"
out=$(undefined /tmp/spoilt.so); ok "a missing symbol would be noticed" 'has "undefined symbol: _ZN3mIr6Server"'
stock=$(undefined $FILES)
boot; ok "a boot: all four in use" '[ "$(grep -c ": in use" <<<"$out")" = 4 ] && in_place $ALL'
out=$(diff <(echo "$stock") <(undefined $FILES) || true); ok "no symbol missing that the system's own files have" '[ -z "$out" ]'
echo "$stock" | sed 's/^/     | /'
ok "the Adreno 619's governor" '[ "$(cat "$K/devfreq/mod_percent")" = 200 ]'
out=$(on $A/bin/compositor start); ok "not twice in one boot" 'has "already started"'
out=$(on $A/bin/compositor status); ok "status" 'has "compositor: on" && [ "$(grep -c ": in use" <<<"$out")" = 4 ]'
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
echo x >>"$R$L/libqt5mir1server.so.1"; boot; ok "one file of qtmir is a newer one: none of qtmir's, but the rest" 'has "another version" && in_place mir-android2-platform mir1 qtubuntu'
out=$(on $A/bin/compositor status); ok "status says so" 'has "qtmir: the system'"'"'s own now (/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1 is another version"'
rm "$R$L/libqt5mir1server.so.1"; down; boot; ok "a file that is gone" 'has "is not on this system"'
f=$(awk '/libmir1server/ { print $1 }' "$R$A"/compositor/sets/mir1.*); echo x >>"$R$A/compositor/files/$f"; on $A/bin/compositor on >/dev/null; boot; ok "a damaged copy" 'has "mir1: the system'"'"'s own (its copy of" && in_place mir-android2-platform qtubuntu'
down; for f in "$R$L"/mir1/server-platform/graphics-android2.so.16 "$R$L"/qt{5,6}/plugins/platforms/libqpa-ubuntumirclient.so; do echo x >>"$f"; done
on $A/bin/compositor on >/dev/null; boot; ok "a system it fits nowhere: nothing used, no boot counted" '! has "in use" && [ "$(tries)" = 0 ]'
fi
down
echo "$n checks"; [ $bad = 0 ] && echo "all passed" || { echo "SOME FAILED"; exit 1; }
