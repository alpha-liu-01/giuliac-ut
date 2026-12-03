#!/bin/sh
# Lomiri aborting when a window that minimized itself is activated (UTDeck's port item P13,
# 2026-12-02): a live test of tools/qtmir's libqt5mir1server.so.1 (qtmir-0003) before it is in an
# image, and a status any time. Made after tools/phone-debug/opaque-region-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/qtmir-live-p13/libqt5mir1server.so.1 \
#       tools/phone-debug/qtmir-minimize-test.sh phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/qtmir-minimize-test.sh install'
#   $SSH 'sh /home/phablet/qtmir-minimize-test.sh restart'    # restarts Lomiri: it loads it
#   $SSH 'python3 -I - :0 90' < tools/phone-debug/x11-iconify-test.py
#   $SSH 'sh -s status' < tools/phone-debug/qtmir-minimize-test.sh       # any time
#   $SSH -t 'sudo sh /home/phablet/qtmir-minimize-test.sh remove'        # then restart
#
# install: copies the library to /run/giuliac-qtmir (a small tmpfs of root's, mounted there without
#   noexec, as /run is noexec) and bind-mounts it over the packaged one, only if both are the
#   expected builds. Lomiri loads it at its next start (restart; the session's apps close). Gone
#   after a reboot.
# remove: unmounts it; after a restart Lomiri runs the image's library again.
# status: which library is on disk and which one the running Lomiri mapped; since Lomiri started,
#   qtmir's line for a window it had nothing to restore to (the patched library) and qtmir's
#   assert (the packaged one, the line before an abort); Lomiri's restarts since boot.
LIB=/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1
STOCK_SHA=0091f7ded4e3b8035bed7a3588cb54b0a1197d681ab6d59b69af3ec4aa041f46
NEW=/home/phablet/libqt5mir1server.so.1
NEW_SHA=46b1afe77e7a7c7d3094e2e9e13489c2136b998fe608e60fa0e083e0be8d2b18
RUN=/run/giuliac-qtmir
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	# A copy from an earlier install: replace it.
	while mountpoint -q "$LIB"; do umount -l "$LIB"; done
	[ "$(sha "$LIB")" = "$STOCK_SHA" ] || { echo "$LIB is not the packaged $STOCK_SHA; stop"; exit 1; }
	[ "$(sha "$NEW")" = "$NEW_SHA" ] || { echo "$NEW is not $NEW_SHA; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=8m giuliac-qtmir "$RUN"
	install -m 644 "$NEW" "$RUN/libqt5mir1server.so.1.new"
	mv -f "$RUN/libqt5mir1server.so.1.new" "$RUN/libqt5mir1server.so.1"
	mount --bind "$RUN/libqt5mir1server.so.1" "$LIB" || exit 1
	findmnt -no OPTIONS "$LIB" | grep -qw noexec && { umount "$LIB"; echo "the bind mount is noexec; stop"; exit 1; }
	# Load it once with the loader from the path Lomiri uses, so a mapping problem shows here and
	# not as a Lomiri that cannot start.
	/lib/ld-linux-aarch64.so.1 --list "$LIB" >/dev/null ||
		{ umount "$LIB"; echo "the loader cannot map $LIB; unmounted, stop"; exit 1; }
	echo "mounted; restart Lomiri (restart) to load it"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$LIB"; do umount -l "$LIB"; done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart Lomiri (restart) to load the image's library again"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
	;;
status)
	case "$(sha "$LIB")" in
	"$NEW_SHA") what="patched (qtmir-0003)" ;;
	"$STOCK_SHA") what="packaged" ;;
	*) what="unknown" ;;
	esac
	mountpoint -q "$LIB" && how=", bind-mounted" || how=""
	echo "library on disk: $what ($(sha "$LIB" | cut -c1-8)$how)"
	pid=$(pgrep -u 32011 -x lomiri | head -1)
	if [ -z "$pid" ]; then
		echo "Lomiri: not running"
	else
		ino=$(stat -L -c %i "$LIB")
		awk '{print $5}' /proc/$pid/maps | grep -qx "$ino" && loaded="the file now on disk" ||
			loaded="another file (restart Lomiri)"
		echo "Lomiri: pid $pid, since $(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value), loaded: $loaded"
		echo "qtmir's lines on minimized windows since Lomiri started:"
		journalctl --user _PID="$pid" --no-pager -o short-precise 2>/dev/null |
			grep -E "no state to restore|previousState" | tail -5 | sed 's/^/  /'
	fi
	echo "Lomiri's asserts and aborts since boot:"
	journalctl --user -b --no-pager -o short-precise 2>/dev/null |
		grep -E "ASSERT: .*previousState|lomiri-full-greeter.service: Main process exited" | tail -5 | sed 's/^/  /'
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
