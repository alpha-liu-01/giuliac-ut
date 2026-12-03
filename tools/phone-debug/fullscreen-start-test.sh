#!/bin/sh
# An X11 game's fullscreen undone right after it starts (UTDeck's port item P14, 2026-12-02): a live
# test of tools/mir1's libmir1server.so.53 (mir1-0004) and tools/qtmir's libqt5mir1server.so.1
# (qtmir-0005) together, before they are in an image, and a status any time. Made after
# tools/phone-debug/landscape-screen-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/mir1-live-p14/libmir1server.so.53 \
#       out/qtmir-live-p14/libqt5mir1server.so.1 tools/phone-debug/fullscreen-start-test.sh \
#       phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/fullscreen-start-test.sh install'
#   $SSH 'sh /home/phablet/fullscreen-start-test.sh restart'      # restarts Lomiri: both load
#   $SSH 'python3 -I - :0 120' < tools/phone-debug/x11-window-watch.py      # while the game starts
#   $SSH 'sh -s status' < tools/phone-debug/fullscreen-start-test.sh        # any time
#   $SSH -t 'sudo sh /home/phablet/fullscreen-start-test.sh remove'         # then restart
#
# install: copies both to /run/giuliac-p14 (a small tmpfs of root's, mounted there without noexec,
#   as /run is noexec) and bind-mounts each over the installed one, only if the installed ones are
#   image d06696b4's and the new ones the expected builds. Lomiri loads them at its next start
#   (restart; the session's apps close). Gone after a reboot.
# remove: unmounts them; after a restart Lomiri runs the image's files again.
# status: which files are on disk and which ones the running Lomiri mapped; qtmir's and Lomiri's
#   lines on new windows' states since Lomiri started; GPU page faults.
MIR=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
MIR_DISK=6995bb94ae83897d02505a1439c3da5caa71274a5cb356d0fe0851678e6236ee
MIR_NEW=7768ed43c5c6d6c4ee39fd0f921b9db63f497c26e6853c4f0d6a840be468a12b
QTMIR=/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1
QTMIR_DISK=519190c4702ba0a398cc0c6e8b358022a80186db2af4062c612603afb372387e
QTMIR_NEW=735ab781895fa36a9f48c6d34d1e0eb3f7329a23273ef5efee39c021f18cf4d1
RUN=/run/giuliac-p14
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
# The installed file, its checksum on the image, the new copy's name in /home/phablet, its checksum.
files() {
	echo "$MIR $MIR_DISK libmir1server.so.53 $MIR_NEW"
	echo "$QTMIR $QTMIR_DISK libqt5mir1server.so.1 $QTMIR_NEW"
}
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	files | while read -r path disk new new_sha; do
		while mountpoint -q "$path"; do umount -l "$path"; done
		[ "$(sha "$path")" = "$disk" ] || { echo "$path is not image d06696b4's; stop"; exit 1; }
		[ "$(sha "/home/phablet/$new")" = "$new_sha" ] || { echo "/home/phablet/$new is not $new_sha; stop"; exit 1; }
	done || exit 1
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=16m giuliac-p14 "$RUN"
	files | while read -r path disk new new_sha; do
		install -m 644 "/home/phablet/$new" "$RUN/$new.new"
		mv -f "$RUN/$new.new" "$RUN/$new"
		mount --bind "$RUN/$new" "$path" || exit 1
	done || { echo "a bind mount failed; run remove"; exit 1; }
	findmnt -no OPTIONS "$MIR" | grep -qw noexec && { echo "the bind mounts are noexec; run remove"; exit 1; }
	# Load both once with the loader from the paths Lomiri uses, so a mapping problem shows here
	# and not as a Lomiri that cannot start.
	for f in "$MIR" "$QTMIR"; do
		/lib/ld-linux-aarch64.so.1 --list "$f" >/dev/null ||
			{ echo "the loader cannot map $f; run remove"; exit 1; }
	done
	echo "mounted; restart Lomiri (restart) to load them"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	files | while read -r path disk new new_sha; do
		while mountpoint -q "$path"; do umount -l "$path"; done
	done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart Lomiri (restart) to run the image's files again"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
	;;
status)
	pid=$(pgrep -u 32011 -x lomiri | head -1)
	files | while read -r path disk new new_sha; do
		case "$(sha "$path")" in
		"$new_sha") what="the test build" ;;
		"$disk") what="image d06696b4's" ;;
		*) what="unknown" ;;
		esac
		mountpoint -q "$path" && how=", bind-mounted" || how=""
		loaded=""
		if [ -n "$pid" ]; then
			ino=$(stat -L -c %i "$path")
			awk '{print $5}' /proc/$pid/maps | grep -qx "$ino" && loaded=", loaded by Lomiri" ||
				loaded=", Lomiri has another file loaded (restart it)"
		fi
		echo "$path: $what ($(sha "$path" | cut -c1-8)$how$loaded)"
	done
	if [ -n "$pid" ]; then
		echo "Lomiri: pid $pid, since $(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)"
		echo "qtmir's and Lomiri's lines on new windows' states since then (last 8):"
		journalctl --user _PID="$pid" --no-pager -o short-precise 2>/dev/null |
			grep -E "keeping the fullscreen|Initial window state is fullscreen|Saved window state is fullscreen" |
			tail -8 | sed 's/^/  /'
	else
		echo "Lomiri: not running"
	fi
	printf 'kernel log: GPU page faults %s (kernel ring only)\n' "$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
