#!/bin/sh
# Opaque X11 windows without copies (UTDeck's graphics paths, optimization C; 2026-12-02): a live
# test of tools/mir1's mir1-0002 and tools/xwayland's xwayland-0004 together, before they are in
# an image, and a status any time. Made after tools/phone-debug/mir1-warning-test.sh and
# xwayland-hybris-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/mir1-live-c/libmir1server.so.53 \
#       out/xwayland-live4/Xwayland tools/phone-debug/opaque-region-test.sh phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/opaque-region-test.sh install'
#   $SSH 'sh /home/phablet/opaque-region-test.sh restart'   # restarts Lomiri: both load
#   $SSH 'python3 -I - :0 --opaque 30 present' < tools/phone-debug/xwayland-dri3-probe.py
#   $SSH 'sh -s status' < tools/phone-debug/opaque-region-test.sh          # any time
#   $SSH -t 'sudo sh /home/phablet/opaque-region-test.sh remove'           # then restart
#
# install: copies both to /run/giuliac-opaque (a small tmpfs of root's, mounted there without
#   noexec, as /run is noexec) and bind-mounts them over Mir's server library and Xwayland, only
#   if the files on disk are image 3f6be1ed's (Mir with mir1-0001, Xwayland with 0001-0003) and
#   the new ones are the expected builds. Mir is part of Lomiri, so Lomiri has to restart
#   (restart; the session's apps close), and the Xwayland Lomiri then starts on the next X11
#   connection is the new one. Gone after a reboot.
# remove: unmounts both; after a restart Lomiri and Xwayland are the image's again.
# status: which Mir and Xwayland are on disk and which ones run; Mir's line on opaque buffers
#   since Lomiri started; Xwayland's errors since boot; GPU page faults.
MIR=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
MIR_DISK_SHA=5a26e7284c01fb62ca104f7873abb4d7656e33d27a98a284b32ef736a3b8cb63
MIR_NEW=/home/phablet/libmir1server.so.53
MIR_NEW_SHA=c4dff45c3c4a5ccb30556a05f22cc3fb3b4304796861e43e2e581ed540182dfa
XW=/usr/bin/Xwayland
XW_DISK_SHA=9c7cc4f50c1391be8239b512527fa1bb4ab357773f9a4fe7fdf34b27e1cc9813
XW_NEW=/home/phablet/Xwayland
XW_NEW_SHA=dd538515db3632f8e03f6c6dbf80104fb31d3f554ec7caf596a0106942948ae6
RUN=/run/giuliac-opaque
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
name() {
	case "$(sha "$1")" in
	"$MIR_NEW_SHA"|"$XW_NEW_SHA") echo "the test build ($(sha "$1" | cut -c1-8))" ;;
	"$MIR_DISK_SHA"|"$XW_DISK_SHA") echo "image 3f6be1ed's ($(sha "$1" | cut -c1-8))" ;;
	*) echo "unknown ($(sha "$1" | cut -c1-8))" ;;
	esac
}
# Whether process $1 runs or maps file $2: "the file now on disk" or "another file".
loaded() {
	ino=$(stat -L -c %i "$2")
	if [ "$(stat -L -c %i /proc/$1/exe 2>/dev/null)" = "$ino" ] ||
		awk '{print $5}' /proc/$1/maps 2>/dev/null | grep -qx "$ino"; then
		echo "the file now on disk"
	else
		echo "another file (it started before an install or remove)"
	fi
}
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	# Copies from an earlier install: replace them.
	while mountpoint -q "$MIR"; do umount -l "$MIR"; done
	while mountpoint -q "$XW"; do umount -l "$XW"; done
	[ "$(sha "$MIR")" = "$MIR_DISK_SHA" ] || { echo "$MIR is not image 3f6be1ed's; stop"; exit 1; }
	[ "$(sha "$XW")" = "$XW_DISK_SHA" ] || { echo "$XW is not image 3f6be1ed's; stop"; exit 1; }
	[ "$(sha "$MIR_NEW")" = "$MIR_NEW_SHA" ] || { echo "$MIR_NEW is not $MIR_NEW_SHA; stop"; exit 1; }
	[ "$(sha "$XW_NEW")" = "$XW_NEW_SHA" ] || { echo "$XW_NEW is not $XW_NEW_SHA; stop"; exit 1; }
	[ "$(device-info get XwaylandShm 2>/dev/null)" = false ] || { echo "XwaylandShm is not false; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=16m giuliac-opaque "$RUN"
	install -m 644 "$MIR_NEW" "$RUN/libmir1server.so.53.new"
	mv -f "$RUN/libmir1server.so.53.new" "$RUN/libmir1server.so.53"
	install -m 755 "$XW_NEW" "$RUN/Xwayland.new"
	mv -f "$RUN/Xwayland.new" "$RUN/Xwayland"
	mount --bind "$RUN/libmir1server.so.53" "$MIR" || exit 1
	mount --bind "$RUN/Xwayland" "$XW" || { umount "$MIR"; exit 1; }
	findmnt -no OPTIONS "$XW" | grep -qw noexec && { umount "$XW"; umount "$MIR"; echo "the bind mounts are noexec; stop"; exit 1; }
	# Load both once with the loader from the paths Lomiri uses, so a mapping problem shows here
	# and not as a Lomiri that cannot start.
	for f in "$MIR" "$XW"; do
		/lib/ld-linux-aarch64.so.1 --list "$f" >/dev/null ||
			{ umount "$XW"; umount "$MIR"; echo "the loader cannot map $f; unmounted, stop"; exit 1; }
	done
	echo "mounted; restart Lomiri (restart) to load both"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$MIR"; do umount -l "$MIR"; done
	while mountpoint -q "$XW"; do umount -l "$XW"; done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart Lomiri (restart) to run the image's Mir and Xwayland again"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service &&
		echo "Lomiri restarted; it starts Xwayland on the next X11 connection"
	;;
status)
	mountpoint -q "$MIR" && how=", bind-mounted" || how=""
	echo "Mir on disk: $(name "$MIR")$how"
	mountpoint -q "$XW" && how=", bind-mounted" || how=""
	echo "Xwayland on disk: $(name "$XW")$how"
	pid=$(pgrep -u 32011 -x lomiri | head -1)
	if [ -n "$pid" ]; then
		echo "Lomiri: pid $pid, since $(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value), Mir loaded: $(loaded "$pid" "$MIR")"
		echo "Mir on opaque buffers (logged once, at the first one drawn):"
		journalctl --user _PID="$pid" --no-pager -o cat 2>/dev/null | grep "Opaque Wayland buffers" | sed 's/^/  /'
	else
		echo "Lomiri: not running"
	fi
	xpid=$(pgrep -x Xwayland | head -1)
	if [ -n "$xpid" ]; then
		echo "Xwayland: pid $xpid, since $(ps -o lstart= -p "$xpid"), runs: $(loaded "$xpid" "$XW")"
	else
		echo "Xwayland: not running (Lomiri starts it when an X11 program connects to :0)"
	fi
	echo "Xwayland's errors since boot (last 5):"
	journalctl --user -b _COMM=Xwayland --no-pager -o short-monotonic 2>/dev/null |
		grep -iE "error|refusing|Fatal|failed" | tail -5 | sed 's/^/  /'
	printf 'kernel log: GPU page faults %s, GPU hang %s (kernel ring only)\n' \
		"$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')" "$(dmesg 2>/dev/null | grep -c 'GPU hang')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
