#!/bin/sh
# Installs the graphics addon on an Ubuntu Touch 24.04-2.x phone with an Adreno GPU, or updates it.
#   sudo sh install.sh            install
#   sudo sh install.sh --check    only say what it would do; writes nothing
#   --compositor                  also the display libraries with fixes, from the next boot on. They stay
#                                 with later updates; --no-compositor leaves them out again
#   --x11                         also X11 programs on the GPU, with --compositor's libraries. It stays too;
#                                 --no-x11 leaves it out again
# It writes to /userdata/ut-graphics-addon, puts two links into ~/.local/bin and, with --compositor, three
# units into /etc/systemd/system. The system's own files are not changed.
# sudo sh /userdata/ut-graphics-addon/bin/uninstall takes it off.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
A=/userdata/ut-graphics-addon
PHONE_USER=phablet
UNITS=/etc/systemd/system
FILES="ut-graphics-addon.service ut-graphics-addon-watch.service ut-graphics-addon-rate.service"
CHECK= COMPOSITOR= X11=
[ ! -d $A/compositor ] || COMPOSITOR=1
for f in $A/compositor/sets/x11.*; do [ ! -e "$f" ] || X11=1; done
for arg; do
	case $arg in
	--check) CHECK=1 ;;
	--compositor) COMPOSITOR=1 ;;
	--no-compositor) COMPOSITOR= X11= ;;
	--x11) COMPOSITOR=1 X11=1 ;;
	--no-x11) X11= ;;
	*) sed -n '2,12s/^# \{0,1\}//p' "$0"; exit 2 ;;
	esac
done
no() { echo "Not installed: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || no "run it as root: sudo sh $0"

. /etc/os-release
[ "$(uname -m)" = aarch64 ] || no "this is for 64-bit ARM phones"
[ "${VERSION_ID:-}" = 24.04 ] && [ -d /userdata ] && getent passwd $PHONE_USER >/dev/null ||
	no "this is for Ubuntu Touch 24.04-2.x"
[ -e /dev/kgsl-3d0 ] || no "this phone has no Adreno GPU on Qualcomm's driver (/dev/kgsl-3d0)"
(cd "$HERE" && sha256sum -c --quiet SHA256SUMS) || no "files are damaged; download it again"
echo "Graphics addon $(cat "$HERE/version")"

# "Adreno750v2", "Adreno (TM) 619": the first digit is the generation
model=$(tr -d '\0' </sys/class/kgsl/kgsl-3d0/gpu_model 2>/dev/null || true)
digits=$(echo "$model" | sed -n 's/^[^0-9]*\([0-9]\{3\}\).*/\1/p')
case $digits in
'') echo "GPU: Adreno, the kernel does not say which. It has to be a 6xx or later" ;;
[1-5]*) no "$model is too old: the driver knows Adreno 6xx and later" ;;
*) echo "GPU: $model" ;;
esac
release=$(uname -r) major=${release%%.*} minor=${release#*.}
minor=${minor%%[!0-9]*}
[ "$major" -gt 5 ] || { [ "$major" = 5 ] && [ "$minor" -ge 4 ]; } ||
	echo "Kernel: WARNING $release; the driver has only been used on 5.4 and later. gpu-check tells if it works"

if [ -n "$COMPOSITOR" ]; then
	for f in $FILES; do
		[ ! -e $UNITS/$f ] || cmp -s $UNITS/$f $A/units/$f || no "$UNITS/$f is there already, and not from this addon"
	done
	# With the installed one in use, the files there are its copies, and say nothing
	echo "Display libraries with fixes:"
	UT_GRAPHICS_ADDON=$HERE sh "$HERE/bin/compositor" status | sed 1d | { [ -n "$X11" ] && cat || grep -v "^  x11:"; }
fi

need=$(($(du -sk "$HERE" | cut -f1) + 51200)) free=$(df -Pk /userdata | awk 'NR == 2 { print $4 }')
[ "$free" -gt "$need" ] || no "it needs $((need / 1024)) MB free, and there are $((free / 1024)) MB"
[ -z "$CHECK" ] || { echo "Nothing was written (--check)."; exit 0; }

# Whole, then in place of an older one. A program that is running keeps the files it has open
[ ! -e $A.new ] || rm -r /userdata/ut-graphics-addon.new
mkdir $A.new
cp -R "$HERE/bin" "$HERE/lib" "$HERE/licenses" "$HERE/version" "$HERE/README.md" $A.new/
if [ -n "$COMPOSITOR" ]; then
	cp -R "$HERE/compositor" "$HERE/units" "$HERE/settings" "$HERE/dbus" $A.new/
	if [ -z "$X11" ]; then # and the files only it has
		rm $A.new/compositor/sets/x11.*
		for f in $A.new/compositor/files/*; do cat $A.new/compositor/sets/* | grep -q " ${f##*/} " || rm "$f"; done
	fi
	mkdir $A.new/state
	[ ! -e $A/state/refresh-rate ] || cp $A/state/refresh-rate $A.new/state/
	# Switched off by hand stays off; after failed boots, a new version gets a new try
	if grep -qs "by hand" $A/state/off; then cp $A/state/off $A.new/state/; fi
fi
chown -R 0:0 $A.new
chmod -R u=rwX,go=rX $A.new
[ ! -e $A.old ] || rm -r /userdata/ut-graphics-addon.old
[ ! -e $A ] || mv $A $A.old
mv $A.new $A
[ ! -e $A.old ] || rm -r /userdata/ut-graphics-addon.old
# Not started now: that would be under a running Lomiri
for f in $FILES; do
	if [ -n "$COMPOSITOR" ]; then
		install -m 644 -o 0 -g 0 $A/units/$f $UNITS/$f
		systemctl -q enable $f
	elif [ -e $UNITS/$f ]; then
		systemctl -q disable $f
		[ $f != ut-graphics-addon-rate.service ] || systemctl -q stop $f
		rm $UNITS/$f
	fi
done
systemctl daemon-reload
sync

# In the user's home folder only as the user: links there may point anywhere
as_user() { runuser -u $PHONE_USER -- "$@"; }
bin=$(getent passwd $PHONE_USER | cut -d: -f6)/.local/bin
as_user mkdir -p "$bin"
for c in gpu-run gpu-check; do
	if [ -e "$bin/$c" ] && [ "$(readlink "$bin/$c")" != $A/bin/$c ]; then
		echo "$bin/$c is there already, and not from this addon: left as it is. Use $A/bin/$c"
	else as_user ln -sfn $A/bin/$c "$bin/$c"; fi
done
echo
as_user env XDG_RUNTIME_DIR="/run/user/$(id -u $PHONE_USER)" $A/bin/gpu-check || bad=1
echo
if [ -z "${bad:-}" ]; then echo "Installed. Open a new terminal, then: gpu-run PROGRAM"
else echo "Installed, but it does not work on this phone yet (MISSING above). Please report that output."; fi
[ -z "$COMPOSITOR" ] || echo "The display libraries are used from the next boot on. Restart the phone, and unlock it once."
