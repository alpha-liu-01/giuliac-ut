#!/bin/sh
# A picture smaller than its fullscreen window (UTDeck's P17; 2026-12-03): a live test of Xwayland
# (xwayland-0006: such a picture scaled to the window by Xwayland itself) before it is in an image,
# and a status any time. Made after tools/phone-debug/xwayland-modes-test.sh; only Xwayland changes.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/xwayland-live6/Xwayland \
#       tools/phone-debug/xwayland-present-scale-test.sh phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/xwayland-present-scale-test.sh install'
#   $SSH 'sh /home/phablet/xwayland-present-scale-test.sh restart'   # restarts Lomiri and Xwayland
#   $SSH 'python3 -I - :0 1576x720 30' < tools/phone-debug/x11-present-scale-test.py
#   $SSH 'sh -s status' < tools/phone-debug/xwayland-present-scale-test.sh   # any time
#   $SSH -t 'sudo sh /home/phablet/xwayland-present-scale-test.sh remove'    # then restart
#
# install: copies the new Xwayland to /run/giuliac-present (a small tmpfs of root's, mounted there
#   without noexec, as /run is noexec) and bind-mounts it over the installed one, only if the
#   installed one is image c64c9b22's and the new one the expected build. Lomiri starts Xwayland
#   from it at its next start (restart; the session's apps close). Gone after a reboot.
# remove: unmounts it; after a restart Lomiri runs the image's Xwayland again.
# status: which Xwayland is on disk and which one runs; Xwayland's scaling lines since Lomiri
#   started; GPU page faults.
XWL=/usr/bin/Xwayland
XWL_DISK=e859363792ffb78766bd1b227c8170b0d51aaaedc354d8a9a8c11aadee3a0dfb
XWL_NEW=9115684787cd69eb0ebb94d631d8a5fe63407e204896ddbdfd183f34d0447785
RUN=/run/giuliac-present
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$XWL"; do umount -l "$XWL"; done
	[ "$(sha "$XWL")" = "$XWL_DISK" ] || { echo "$XWL is not image c64c9b22's; stop"; exit 1; }
	[ "$(sha /home/phablet/Xwayland)" = "$XWL_NEW" ] || { echo "/home/phablet/Xwayland is not $XWL_NEW; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=8m giuliac-present "$RUN"
	install -m 755 /home/phablet/Xwayland "$RUN/Xwayland.new"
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
	"$XWL_DISK") what="image c64c9b22's" ;;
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
		echo "Xwayland's scaling lines since then (last 8; its standard error is Lomiri's):"
		journalctl --user --since "$(date -d "$started" '+%Y-%m-%d %H:%M:%S')" --no-pager -o short-precise \
			2>/dev/null | grep -E "XWAYLAND: (scaling|no longer)" | tail -8 | sed 's/^/  /'
	else
		echo "Lomiri: not running"
	fi
	printf 'kernel log: GPU page faults %s (kernel ring only)\n' "$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
