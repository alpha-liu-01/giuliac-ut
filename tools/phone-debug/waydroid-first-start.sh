#!/bin/sh
# Lets a phone meet Android as after a new installation, without losing the Android it has:
#   sh waydroid-first-start.sh begin   Android's data and app entries aside, then a first start
#   sh waydroid-first-start.sh back    the old ones in place again; the new ones stay aside as well
#   sh waydroid-first-start.sh status  which one is in use
# As the phone's user, not as root. Nothing is deleted or copied, only renamed in the same folder. The images and
# the addon are not touched. A copy of this file goes along with the old data, as /tmp does not outlive a restart.
set -eu
S=$HOME/.local/share
OLD=$S/waydroid.before-first-start NEW=$S/waydroid.from-first-start
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}"
no() { echo "Nothing was changed: $*" >&2; exit 1; }
stopped() {
	waydroid status 2>/dev/null | grep -q '^Session:.*RUNNING' && no "Android is running. Stop it first: waydroid session stop"
	grep -q " $S/waydroid/data " /proc/self/mountinfo && no "Android's data is still in use; wait a moment"
	return 0
}
# $1 aside as $2, with the app entries in it
aside() {
	mkdir "$2" "$2/applications"
	for f in "$S"/applications/waydroid.*.desktop "$S/applications/Waydroid.desktop"; do
		[ ! -e "$f" ] || mv "$f" "$2/applications/"
	done
	[ ! -e "$1" ] || mv "$1" "$2/waydroid"
}
[ "$(id -u)" != 0 ] || no "run it as the phone's user, without sudo"
case ${1:-} in
begin)
	[ ! -e "$OLD" ] || no "$OLD is there already; first: sh $0 back"
	[ -d "$S/waydroid/data" ] || no "there is no Android data in $S/waydroid"
	stopped
	aside "$S/waydroid" "$OLD"
	cp "$0" "$OLD/waydroid-first-start.sh"
	echo "The Android you had is in $OLD. To get it back: sh $OLD/waydroid-first-start.sh back"
	# As the addon's installer does after it got the image
	systemctl --user start --no-block waydroid-session.service
	echo "Android starts for the first time." ;;
back)
	[ -d "$OLD/waydroid" ] || no "there is nothing to put back"
	[ ! -e "$NEW" ] || no "$NEW is there already, from an earlier test"
	stopped
	aside "$S/waydroid" "$NEW"
	mv "$OLD/waydroid" "$S/waydroid"
	for f in "$OLD"/applications/*.desktop; do [ ! -e "$f" ] || mv "$f" "$S/applications/"; done
	mv "$OLD/waydroid-first-start.sh" "$NEW/" 2>/dev/null || true
	rmdir "$OLD/applications" "$OLD"
	echo "The Android you had is in place. The one of the test is in $NEW" ;;
status)
	[ -d "$OLD" ] && echo "in use: the Android of the test; yours is aside" || echo "in use: your Android" ;;
*) sed -n '2,7s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
