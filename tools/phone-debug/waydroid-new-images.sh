#!/bin/sh
# Puts other Android images on a phone for a test, with a way back to the images and the data it has:
#   sudo sh waydroid-new-images.sh begin FOLDER   system.img, vendor.img and SHA256SUMS from FOLDER
#   sudo sh waydroid-new-images.sh next FOLDER    other images in the same test; Android's data and the way back stay
#   sudo sh waydroid-new-images.sh back           the images and Android's data from before
#   sudo sh waydroid-new-images.sh status         which ones are in use
# Android keeps its data and is updated in place; a copy of the data from before is made first.
# Nothing is deleted: what goes out of use gets another name. A copy of this file stays with the old data, as
# /tmp does not outlive a restart.
set -eu
W=/var/lib/waydroid
no() { echo "Nothing was changed: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || no "run it with sudo"
U=${SUDO_USER:-phablet}
S=$(getent passwd "$U" | cut -d: -f6)/.local/share
OLD=$S/waydroid.before-new-images NEW=$S/waydroid.from-new-images
RUN=/run/user/$(id -u "$U")
user() { runuser -u "$U" -- env XDG_RUNTIME_DIR="$RUN" DBUS_SESSION_BUS_ADDRESS="unix:path=$RUN/bus" "$@"; }
in_use() { grep -q " $S/waydroid/data \| $W/rootfs " /proc/self/mountinfo; }
stop() {
	echo "Stopping Android."
	user waydroid session stop >/dev/null 2>&1 || true
	systemctl stop waydroid-container.service
	n=0
	while in_use; do
		n=$((n + 1))
		[ $n -lt 30 ] || { systemctl start waydroid-container.service; no "Android did not stop"; }
		sleep 1
	done
}
start() {
	sync
	systemctl start waydroid-container.service
	user systemctl --user start --no-block waydroid-session.service
	echo "Android is starting."
}
case ${1:-} in
begin)
	F=${2:?the folder with the new images}
	for f in system.img vendor.img SHA256SUMS; do [ -f "$F/$f" ] || no "there is no $F/$f"; done
	[ ! -e "$OLD" ] && [ ! -e "$W/images.before" ] || no "there is a test already; first: sudo sh $OLD/waydroid-new-images.sh back"
	[ -d "$S/waydroid/data" ] && [ -f "$W/images/system.img" ] || no "there is no Android here"
	(cd "$F" && sha256sum -c --quiet SHA256SUMS) || no "the images in $F are damaged"
	need=$(($(du -sk "$S/waydroid" | cut -f1) + $(du -sk "$F" | cut -f1) + 1048576))
	[ "$(df -Pk "$S" | awk 'NR==2 { print $4 }')" -gt $need ] || no "not enough space, $((need / 1024)) MB are needed"
	# What takes long, or can fail, comes before the renaming
	rm -rf "$W/images.new"
	mkdir "$W/images.new"
	cp "$F/system.img" "$F/vendor.img" "$W/images.new/"
	(cd "$W/images.new" && sha256sum -c --quiet "$F/SHA256SUMS") || no "the images could not be copied"
	stop
	echo "Copying Android's data."
	mkdir "$OLD"
	cp "$0" "$OLD/waydroid-new-images.sh"
	if ! cp -a "$S/waydroid" "$OLD/waydroid"; then
		mv "$OLD" "$OLD.incomplete-$(date +%s)"
		start
		no "Android's data could not be copied"
	fi
	mv "$W/images" "$W/images.before"
	mv "$W/images.new" "$W/images"
	start
	echo "To go back: sudo sh $OLD/waydroid-new-images.sh back" ;;
next)
	F=${2:?the folder with the new images}
	for f in system.img vendor.img SHA256SUMS; do [ -f "$F/$f" ] || no "there is no $F/$f"; done
	[ -d "$OLD/waydroid" ] && [ -d "$W/images.before" ] || no "there is no test yet; first: begin FOLDER"
	(cd "$F" && sha256sum -c --quiet SHA256SUMS) || no "the images in $F are damaged"
	need=$(($(du -sk "$F" | cut -f1) + 1048576))
	[ "$(df -Pk "$W" | awk 'NR==2 { print $4 }')" -gt $need ] || no "not enough space, $((need / 1024)) MB are needed"
	rm -rf "$W/images.new"
	mkdir "$W/images.new"
	cp "$F/system.img" "$F/vendor.img" "$W/images.new/"
	(cd "$W/images.new" && sha256sum -c --quiet "$F/SHA256SUMS") || no "the images could not be copied"
	stop
	tried=$W/images.tried-$(date +%Y%m%d-%H%M%S)
	mv "$W/images" "$tried"
	mv "$W/images.new" "$W/images"
	cp "$0" "$OLD/waydroid-new-images.sh"
	start
	echo "The images tried until now: $tried"
	echo "To go back: sudo sh $OLD/waydroid-new-images.sh back" ;;
back)
	[ -d "$OLD/waydroid" ] && [ -d "$W/images.before" ] || no "there is nothing to go back to"
	[ ! -e "$NEW" ] && [ ! -e "$W/images.tried" ] || no "$NEW or $W/images.tried is there already, from an earlier test"
	stop
	mv "$W/images" "$W/images.tried"
	mv "$W/images.before" "$W/images"
	mv "$S/waydroid" "$NEW"
	mv "$OLD/waydroid" "$S/waydroid"
	mv "$OLD/waydroid-new-images.sh" "$NEW.sh"
	rmdir "$OLD"
	start
	echo "The images and the data from before are in place. Those of the test: $W/images.tried and $NEW" ;;
status)
	[ -d "$W/images.before" ] && echo "in use: the new images; the ones from before are kept" || echo "in use: no test images" ;;
*) sed -n '2,9s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
