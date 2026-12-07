#!/bin/sh
# UTDeck's touch controls for X11 games (UTDeck's P16; 2026-12-06): a live test of Xwayland
# (xwayland-0007: a finger on one of UTDeck's touch controls sent to UTDeck's input helper instead
# of the X client) before it is in an image, and a status any time. Made after
# tools/phone-debug/xwayland-present-scale-test.sh; only Xwayland changes. The files are copied to
# the phone's /tmp (a tmpfs), not to its storage.
#
#   O="-o UserKnownHostsFile=out/known_hosts -o HostKeyAlias=10.42.0.1"; P=phablet@<phone>
#   scp $O out/xwayland-build/Xwayland tools/phone-debug/xwayland-touch-controls-test.sh $P:/tmp/
#   ssh $O $P 'sudo sh /tmp/xwayland-touch-controls-test.sh install'
#   ssh $O $P 'sh /tmp/xwayland-touch-controls-test.sh restart'   # restarts Lomiri and Xwayland
#   ssh $O $P 'python3 -I - on 40' < tools/phone-debug/utdeck-touch-recorder.py   # with a client:
#   ssh $O $P 'python3 -I - :0 --window 30' < tools/phone-debug/x11-screen-probe.py
#   ssh $O $P 'sh /tmp/xwayland-touch-controls-test.sh status'    # any time
#   ssh $O $P 'sudo sh /tmp/xwayland-touch-controls-test.sh remove'   # then restart
#
# install: copies the new Xwayland to /run/giuliac-touch (a small tmpfs of root's, mounted there
#   without noexec, as /run is noexec) and bind-mounts it over the installed one, only if the
#   installed one is the image's (xwayland-0001 to 0006) and the new one the expected build. Lomiri
#   starts Xwayland from it at its next start (restart; the session's apps close). Gone after a
#   reboot.
# remove: unmounts it; after a restart Lomiri runs the image's Xwayland again.
# status: which Xwayland is on disk and which one runs; Xwayland's lines about UTDeck's touch
#   controls since Lomiri started; GPU page faults.
XWL=/usr/bin/Xwayland
XWL_DISK=9115684787cd69eb0ebb94d631d8a5fe63407e204896ddbdfd183f34d0447785
XWL_NEW=66163a00ca27223b231a73f5cf525c4e9fddff4a63f8b2fe76497787ca94c7fd
SRC=/tmp/Xwayland
RUN=/run/giuliac-touch
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$XWL"; do umount -l "$XWL"; done
	[ "$(sha "$XWL")" = "$XWL_DISK" ] || { echo "$XWL is not the image's (xwayland-0001 to 0006); stop"; exit 1; }
	[ "$(sha "$SRC")" = "$XWL_NEW" ] || { echo "$SRC is not $XWL_NEW; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=8m giuliac-touch "$RUN"
	install -m 755 "$SRC" "$RUN/Xwayland.new"
	mv -f "$RUN/Xwayland.new" "$RUN/Xwayland"
	mount --bind "$RUN/Xwayland" "$XWL" || { echo "the bind mount failed; run remove"; exit 1; }
	findmnt -no OPTIONS "$XWL" | grep -qw noexec && { echo "the bind mount is noexec; run remove"; exit 1; }
	# Load it with the loader from the path Lomiri uses, so a mapping problem shows here and not as
	# an X server that cannot start.
	/lib/ld-linux-aarch64.so.1 --list "$XWL" >/dev/null || { echo "the loader cannot map $XWL; run remove"; exit 1; }
	echo "mounted; restart Lomiri (restart) to start Xwayland from it"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$XWL"; do umount -l "$XWL"; done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart Lomiri (restart) to run the image's Xwayland again"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
	;;
status)
	case "$(sha "$XWL")" in
	"$XWL_NEW") what="the test build" ;;
	"$XWL_DISK") what="the image's" ;;
	*) what="unknown" ;;
	esac
	mountpoint -q "$XWL" && how=", bind-mounted" || how=""
	pid=$(pgrep -u 32011 -x Xwayland | head -1)
	if [ -n "$pid" ]; then
		# The file's device and inode as /proc/PID/maps writes them (an inode number alone can
		# match another file system's)
		dev=$((0x$(stat -L -c %D "$XWL")))
		id=$(printf '%02x:%02x %s' $(((dev >> 8) & 0xfff)) $(((dev & 0xff) | ((dev >> 12) & 0xfff00))) \
			"$(stat -L -c %i "$XWL")")
		awk '{print $4, $5}' /proc/$pid/maps | grep -qx "$id" && loaded=", in use by Xwayland $pid" ||
			loaded=", Xwayland $pid runs another file (restart Lomiri)"
	else
		loaded=", no Xwayland running"
	fi
	echo "$XWL: $what ($(sha "$XWL" | cut -c1-8)$how$loaded)"
	if pgrep -u 32011 -x lomiri >/dev/null; then
		started=$(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)
		echo "Lomiri: since $started"
		echo "Xwayland's touch control and scaling lines since then (last 8; its standard error is Lomiri's):"
		journalctl --user --since "$(date -d "$started" '+%Y-%m-%d %H:%M:%S')" --no-pager -o short-precise \
			2>/dev/null | grep -E "XWAYLAND: (UTDeck touch|scaling|no longer)" | tail -8 | sed 's/^/  /'
	else
		echo "Lomiri: not running"
	fi
	printf 'kernel log: GPU page faults %s (kernel ring only)\n' "$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
