#!/bin/sh
# Lower resolutions for X11 games (UTDeck's P15; 2026-12-03): a live test of Xwayland
# (xwayland-0005: modes of the screen's shape, and a window using a smaller mode scaled to the
# output by Xwayland itself) and Mir's server library (mir1-0005: a fullscreen X11 window kept at
# its client's emulated mode's size) together, before they are in an image, and a status any time.
# Made after tools/phone-debug/landscape-screen-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/xwayland-live5/Xwayland \
#       out/mir1-live-modes/libmir1server.so.53 tools/phone-debug/xwayland-modes-test.sh \
#       phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/xwayland-modes-test.sh install'
#   $SSH 'sh /home/phablet/xwayland-modes-test.sh restart'    # restarts Lomiri: both load
#   $SSH 'python3 -I - :0 1576x720 30' < tools/phone-debug/x11-mode-test.py
#   $SSH 'sh -s status' < tools/phone-debug/xwayland-modes-test.sh       # any time
#   $SSH -t 'sudo sh /home/phablet/xwayland-modes-test.sh remove'        # then restart
#
# install: copies both files to /run/giuliac-modes (a small tmpfs of root's, mounted there without
#   noexec, as /run is noexec) and bind-mounts each over the installed one, only if the installed
#   ones are image 70992933's and the new ones the expected builds. Lomiri loads Mir and starts
#   Xwayland from them at its next start (restart; the session's apps close). Gone after a reboot.
# remove: unmounts them; after a restart Lomiri runs the image's files again.
# status: which files are on disk and which the running Lomiri and Xwayland mapped; Xwayland's
#   scaling lines since Lomiri started; GPU page faults.
MIR=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
MIR_DISK=7768ed43c5c6d6c4ee39fd0f921b9db63f497c26e6853c4f0d6a840be468a12b
MIR_NEW=f83c989fb646b013ea2c89b49b0e80132d93a9f136fd2e6bc594b4b96e0891b7
XWL=/usr/bin/Xwayland
XWL_DISK=dd538515db3632f8e03f6c6dbf80104fb31d3f554ec7caf596a0106942948ae6
XWL_NEW=e859363792ffb78766bd1b227c8170b0d51aaaedc354d8a9a8c11aadee3a0dfb
RUN=/run/giuliac-modes
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
# The installed file, its checksum on the image, the new copy's name in /home/phablet, its checksum,
# the process that maps it.
files() {
	echo "$MIR $MIR_DISK libmir1server.so.53 $MIR_NEW lomiri"
	echo "$XWL $XWL_DISK Xwayland $XWL_NEW Xwayland"
}
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	files | while read -r path disk new new_sha proc; do
		while mountpoint -q "$path"; do umount -l "$path"; done
		[ "$(sha "$path")" = "$disk" ] || { echo "$path is not image 70992933's; stop"; exit 1; }
		[ "$(sha "/home/phablet/$new")" = "$new_sha" ] || { echo "/home/phablet/$new is not $new_sha; stop"; exit 1; }
	done || exit 1
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=24m giuliac-modes "$RUN"
	files | while read -r path disk new new_sha proc; do
		install -m "$(stat -c %a "$path")" "/home/phablet/$new" "$RUN/$new.new"
		mv -f "$RUN/$new.new" "$RUN/$new"
		mount --bind "$RUN/$new" "$path" || exit 1
	done || { echo "a bind mount failed; run remove"; exit 1; }
	findmnt -no OPTIONS "$MIR" | grep -qw noexec && { echo "the bind mounts are noexec; run remove"; exit 1; }
	# Load both with the loader from the paths Lomiri uses, so a mapping problem shows here and
	# not as a Lomiri that cannot start.
	for f in "$MIR" "$XWL"; do
		/lib/ld-linux-aarch64.so.1 --list "$f" >/dev/null ||
			{ echo "the loader cannot map $f; run remove"; exit 1; }
	done
	echo "mounted; restart Lomiri (restart) to load them"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	files | while read -r path disk new new_sha proc; do
		while mountpoint -q "$path"; do umount -l "$path"; done
	done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart Lomiri (restart) to run the image's files again"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
	;;
status)
	files | while read -r path disk new new_sha proc; do
		case "$(sha "$path")" in
		"$new_sha") what="the test build" ;;
		"$disk") what="image 70992933's" ;;
		*) what="unknown" ;;
		esac
		mountpoint -q "$path" && how=", bind-mounted" || how=""
		pid=$(pgrep -u 32011 -x "$proc" | head -1)
		if [ -n "$pid" ]; then
			# The file's device and inode as /proc/PID/maps writes them (an inode number alone can
			# match another file system's)
			dev=$((0x$(stat -L -c %D "$path")))
			id=$(printf '%02x:%02x %s' $(((dev >> 8) & 0xfff)) $(((dev & 0xff) | ((dev >> 12) & 0xfff00))) \
				"$(stat -L -c %i "$path")")
			awk '{print $4, $5}' /proc/$pid/maps | grep -qx "$id" && loaded=", in use by $proc $pid" ||
				loaded=", $proc $pid runs another file (restart Lomiri)"
		else
			loaded=", no $proc running"
		fi
		echo "$path: $what ($(sha "$path" | cut -c1-8)$how$loaded)"
	done
	pid=$(pgrep -u 32011 -x lomiri | head -1)
	if [ -n "$pid" ]; then
		echo "Lomiri: pid $pid, since $(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)"
		echo "Xwayland's scaling lines since then (last 8; its standard error is Lomiri's):"
		since=$(date -d "$(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)" \
			'+%Y-%m-%d %H:%M:%S')
		journalctl --user --since "$since" --no-pager -o short-precise 2>/dev/null |
			grep -E "XWAYLAND: (scaling|no longer)|mode .* is not available" |
			tail -8 | sed 's/^/  /'
	else
		echo "Lomiri: not running"
	fi
	ls /tmp/.X11-unix/ 2>/dev/null | tr '\n' ' ' | sed 's/^/X sockets: /'; echo
	printf 'kernel log: GPU page faults %s (kernel ring only)\n' "$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
