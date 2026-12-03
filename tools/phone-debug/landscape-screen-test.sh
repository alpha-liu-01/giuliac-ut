#!/bin/sh
# A landscape X screen while Lomiri shows landscape (UTDeck's "a landscape X screen", P7;
# 2026-12-02): a live test of Lomiri's Shell.qml (patches/lomiri/0002), qtmir's server library
# (qtmir-0004) and Mir's server library (mir1-0003) together, before they are in an image, and a
# status any time. Made after tools/phone-debug/qtmir-minimize-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/mir1-live-turn/libmir1server.so.53 \
#       out/qtmir-live-turn/libqt5mir1server.so.1 <the patched Shell.qml> \
#       tools/phone-debug/landscape-screen-test.sh phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/landscape-screen-test.sh install'
#   $SSH 'sh /home/phablet/landscape-screen-test.sh restart'     # restarts Lomiri: all three load
#   $SSH 'python3 -I - :0 --watch 30' < tools/phone-debug/x11-screen-probe.py
#   $SSH 'sh -s status' < tools/phone-debug/landscape-screen-test.sh        # any time
#   $SSH -t 'sudo sh /home/phablet/landscape-screen-test.sh remove'         # then restart
#
# install: copies the three files to /run/giuliac-landscape (a small tmpfs of root's, mounted there
#   without noexec, as /run is noexec) and bind-mounts each over the installed one, only if the
#   installed ones are image 67923212's and the new ones the expected builds. Lomiri loads them at
#   its next start (restart; the session's apps close). Gone after a reboot.
# remove: unmounts them; after a restart Lomiri runs the image's files again.
# status: which files are on disk and which libraries the running Lomiri mapped; Mir's lines on
#   Xwayland's outputs since Lomiri started (one per change of Lomiri's orientation); qtmir's
#   warning if it found no such Mir; GPU page faults.
MIR=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
MIR_DISK=c4dff45c3c4a5ccb30556a05f22cc3fb3b4304796861e43e2e581ed540182dfa
MIR_NEW=6995bb94ae83897d02505a1439c3da5caa71274a5cb356d0fe0851678e6236ee
QTMIR=/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1
QTMIR_DISK=46b1afe77e7a7c7d3094e2e9e13489c2136b998fe608e60fa0e083e0be8d2b18
QTMIR_NEW=519190c4702ba0a398cc0c6e8b358022a80186db2af4062c612603afb372387e
SHELL_QML=/usr/share/lomiri/Shell.qml
SHELL_DISK=12509e4732b3403881ad4a0d0a4f725e8b942aa4fc20b057b2bce0c8323ed9cd
SHELL_NEW=5fe42c34375ce05f910ee66ae821fb34a805253a187e1787813b909388344861
RUN=/run/giuliac-landscape
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
# The installed file, its checksum on the image, the new copy's name in /home/phablet, its checksum.
files() {
	echo "$MIR $MIR_DISK libmir1server.so.53 $MIR_NEW"
	echo "$QTMIR $QTMIR_DISK libqt5mir1server.so.1 $QTMIR_NEW"
	echo "$SHELL_QML $SHELL_DISK Shell.qml $SHELL_NEW"
}
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	files | while read -r path disk new new_sha; do
		while mountpoint -q "$path"; do umount -l "$path"; done
		[ "$(sha "$path")" = "$disk" ] || { echo "$path is not image 67923212's; stop"; exit 1; }
		[ "$(sha "/home/phablet/$new")" = "$new_sha" ] || { echo "/home/phablet/$new is not $new_sha; stop"; exit 1; }
	done || exit 1
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=16m giuliac-landscape "$RUN"
	files | while read -r path disk new new_sha; do
		install -m 644 "/home/phablet/$new" "$RUN/$new.new"
		mv -f "$RUN/$new.new" "$RUN/$new"
		mount --bind "$RUN/$new" "$path" || exit 1
	done || { echo "a bind mount failed; run remove"; exit 1; }
	findmnt -no OPTIONS "$MIR" | grep -qw noexec && { echo "the bind mounts are noexec; run remove"; exit 1; }
	# Load both libraries once with the loader from the paths Lomiri uses, so a mapping problem
	# shows here and not as a Lomiri that cannot start.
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
		"$disk") what="image 67923212's" ;;
		*) what="unknown" ;;
		esac
		mountpoint -q "$path" && how=", bind-mounted" || how=""
		loaded=""
		if [ -n "$pid" ] && [ "${path%.qml}" = "$path" ]; then
			ino=$(stat -L -c %i "$path")
			awk '{print $5}' /proc/$pid/maps | grep -qx "$ino" && loaded=", loaded by Lomiri" ||
				loaded=", Lomiri has another file loaded (restart it)"
		fi
		echo "$path: $what ($(sha "$path" | cut -c1-8)$how$loaded)"
	done
	if [ -n "$pid" ]; then
		echo "Lomiri: pid $pid, since $(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)"
		echo "Mir's and qtmir's lines on Lomiri's orientation since then (last 6):"
		journalctl --user _PID="$pid" --no-pager -o short-precise 2>/dev/null |
			grep -E "Xwayland's outputs|setShellOrientationAngle|shellOrientationAngle" | tail -6 | sed 's/^/  /'
	else
		echo "Lomiri: not running"
	fi
	ls /tmp/.X11-unix/ 2>/dev/null | tr '\n' ' ' | sed 's/^/X sockets: /'; echo
	printf 'kernel log: GPU page faults %s (kernel ring only)\n' "$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
