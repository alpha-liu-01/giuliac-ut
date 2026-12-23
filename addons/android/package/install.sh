#!/bin/sh
# Installs the Android apps addon on an Ubuntu Touch 24.04-2.x phone, or updates it.
#   sudo sh install.sh            install
#   sudo sh install.sh --check    only say what it would do; writes nothing
#   --no-location                 leave out Android's location from Ubuntu Touch
#   --images ADDRESS              get the Android image from there, also in place of one that is installed
# It writes to /userdata/ut-android-addon, /etc/systemd/system and ~/.config/systemd/user; the system
# itself is not changed. sudo /userdata/ut-android-addon/bin/addon uninstall takes it off again.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
A=/userdata/ut-android-addon
UNITS=/etc/systemd/system
PHONE_USER=phablet
CHECK= LOCATION=1 IMAGES=
while [ $# -gt 0 ]; do
	case $1 in
	--check) CHECK=1 ;;
	--no-location) LOCATION= ;;
	--images) IMAGES=${2:-}; [ $# -gt 1 ] && shift ;;
	*) sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2 ;;
	esac
	shift
done
no() { echo "Not installed: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || no "run it as root: sudo sh $0"

# The phone
. /etc/os-release
[ "$(uname -m)" = aarch64 ] || no "this is for 64-bit ARM phones"
[ "${VERSION_ID:-}" = 24.04 ] && [ -d /userdata ] && getent passwd $PHONE_USER >/dev/null ||
	no "this is for Ubuntu Touch 24.04-2.x"
[ -e /usr/libexec/waydroid-autoconfig ] && no "this system has all of it built in already"
[ -d /usr/lib/waydroid/tools ] || no "this system has no Waydroid"
for program in python3 debugfs lxc-attach runuser sha256sum; do
	command -v $program >/dev/null || no "this system has no $program"
done
HOME_DIR=$(getent passwd $PHONE_USER | cut -d: -f6)
as_user() { runuser -u $PHONE_USER -- env XDG_RUNTIME_DIR="/run/user/$(id -u $PHONE_USER)" "$@"; }

# The files
(cd "$HERE" && sha256sum -c --quiet SHA256SUMS) || no "files are damaged; download it again"
echo "Android apps addon $(cat "$HERE/version")"

stock=$(cd /usr/lib/waydroid/tools && find . -type f ! -path '*/__pycache__/*' | LC_ALL=C sort | tr '\n' '\0' | xargs -0 sha256sum | sha256sum | cut -c1-64)
if [ -e $A/version ] && awk '$5 == "/usr/lib/waydroid/tools" { f = 1 } END { exit !f }' /proc/self/mountinfo; then
	echo "Waydroid: patched by the installed addon ($(cat $A/version)), which this replaces"
elif [ -d "$HERE/tools/$stock" ]; then
	echo "Waydroid: $(cat "$HERE/tools/$stock.version"), which the addon has patches for"
else
	echo "Waydroid: WARNING a version the addon has no patches for. Android will work, but in one window"
fi

# An older vendor's libraries, if there are any for it. ro.vndk.version is empty from Android 15 on
vndk=$(getprop ro.vndk.version 2>/dev/null || true)
[ -n "$vndk" ] && [ -d "$HERE/vndk-compat/$vndk" ] || {
	case $vndk in
	'' | *[!0-9]*) ;;
	*) [ "$vndk" -lt 34 ] && echo "Hardware: WARNING the phone's vendor is of VNDK $vndk, and the addon has no libraries for it. Android may not start" ;;
	esac
	vndk=
}
[ -n "$vndk" ] && echo "Hardware: with VNDK $vndk's libraries, for this phone's vendor"

release=$(uname -r)
major=${release%%.*} minor=${release#*.}
minor=${minor%%[!0-9]*}
SHARE=
if [ "$major" -gt 5 ] || { [ "$major" = 5 ] && [ "$minor" -ge 12 ]; }; then
	SHARE=1
	echo "Shared folder: possible, off until you switch it on"
else
	echo "Shared folder: not on this phone (kernel $release, it needs 5.12)"
fi
[ -n "$LOCATION" ] && echo "Location: Android gets it from Ubuntu Touch" || echo "Location: left out"

if LC_ALL=C grep -qaF "no state to restore the minimized window" /usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1; then
	echo "App windows: from the first start on"
else
	echo "App windows: not by themselves. Without the graphics addon Lomiri ends when a left app comes back"
fi
echo "Vibration: with a strength of its own, if the motor is one the addon knows"
# The image: a new one is got only if there is none, or if asked for
get=$IMAGES
if [ -z "$get" ] && [ ! -e /var/lib/waydroid/images/system.img ]; then
	get=$(grep -v '^#' "$HERE/images-address" || true)
	[ -n "$get" ] || echo "Android image: none is installed, and the addon has no address for it yet: --images ADDRESS"
fi
[ -z "$get" ] || echo "Android image: from $get"

need=$(($(du -sk "$HERE" | cut -f1) + 102400))
free=$(df -Pk /userdata | awk 'NR == 2 { print $4 }')
[ "$free" -gt "$need" ] || no "it needs $((need / 1024)) MB free, and there are $((free / 1024)) MB"
[ -n "$CHECK" ] && { echo "Nothing was written (--check)."; exit 0; }
waydroid status 2>/dev/null | grep -q '^Session:.*RUNNING' && no "Android is running. Stop it first: waydroid session stop"

# Files in units/ of somebody else's making are not overwritten
for f in ut-android-addon.service waydroid-share.path waydroid-share.service; do
	[ ! -e "$UNITS/$f" ] || { [ -e $A/installed ] && grep -qxF "$UNITS/$f" $A/installed; } ||
		no "$UNITS/$f is there already, and not from this addon"
done

# Whole, then in place of an older one
new=$A.new
[ -e "$new" ] && rm -r /userdata/ut-android-addon.new
mkdir "$new"
cp -R "$HERE/bin" "$HERE/tools" "$HERE/licenses" "$HERE/version" "$HERE/images-address" "$HERE/README.md" "$new/"
[ -n "$SHARE" ] || rm "$new/bin/waydroid-share"
[ -n "$LOCATION" ] || rm "$new/bin/waydroid-gnss-bridge.py"
mkdir "$new/vndk-compat"
[ -z "$vndk" ] || cp -pR "$HERE/vndk-compat/$vndk" "$HERE/vndk-compat/$vndk.conf" "$new/vndk-compat/"
chown -R 0:0 "$new"
chmod -R u=rwX,go=rX "$new"

list=$new/installed
put() { # file, target
	install -D -m 644 -o 0 -g 0 "$1" "$2"
	echo "$2" >>"$list"
}
systemctl stop waydroid-container.service 2>/dev/null || true
if [ -e $A/installed ]; then # an older one: off, whatever of it this one still has
	while read -r f; do
		case $f in
		"$UNITS"/*.d/*) rm -f "$f" ;;
		"$UNITS"/*) systemctl disable --now "${f##*/}" 2>/dev/null </dev/null || true; rm -f "$f" ;;
		"$HOME_DIR"/.config/systemd/user/*)
			as_user systemctl --user disable --now "${f##*/}" 2>/dev/null </dev/null || true
			as_user rm -f "$f" </dev/null ;;
		esac
	done <$A/installed
	# Also if it was started by hand; or the folder shown would be the one removed below
	$A/bin/addon stop
fi
put "$HERE/units/ut-android-addon.service" $UNITS/ut-android-addon.service
put "$HERE/units/waydroid-container.conf" $UNITS/waydroid-container.service.d/ut-android-addon.conf
if [ -n "$SHARE" ]; then
	put "$HERE/units/waydroid-share.path" $UNITS/waydroid-share.path
	put "$HERE/units/waydroid-share.service" $UNITS/waydroid-share.service
fi
user_units=$HOME_DIR/.config/systemd/user
as_user mkdir -p "$user_units"
for f in waydroid-session.service waydroid-vibrator.service ${LOCATION:+waydroid-gnss.service}; do
	as_user sh -c 'cat >"$1"' sh "$user_units/$f" <"$HERE/user-units/$f"
	echo "$user_units/$f" >>"$list"
done
if [ -e $A ]; then
	[ -e $A.old ] && rm -r /userdata/ut-android-addon.old
	mv $A $A.old
fi
mv "$new" $A
[ -e $A.old ] && rm -r /userdata/ut-android-addon.old
sync

systemctl daemon-reload
systemctl enable --now ut-android-addon.service
[ -z "$SHARE" ] || { systemctl enable waydroid-share.service; systemctl enable --now waydroid-share.path; }
as_user systemctl --user daemon-reload || true
[ -z "$LOCATION" ] || as_user systemctl --user enable --now waydroid-gnss.service ||
	echo "The location bridge starts after the next restart of the phone"
as_user systemctl --user enable --now waydroid-vibrator.service ||
	echo "Android's vibration strength works after the next restart of the phone"
# It looks for the motor first, and the status below should have what it found
for _ in 1 2 3 4 5; do
	[ ! -e "/run/user/$(id -u $PHONE_USER)/ut-android-vibration.json" ] &&
		as_user systemctl --user is-active -q waydroid-vibrator.service || break
	sleep 1
done
echo
$A/bin/addon status
echo
echo "Installed."
[ -z "$get" ] || $A/bin/addon images "$get"
