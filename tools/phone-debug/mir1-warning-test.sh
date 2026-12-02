#!/bin/sh
# Mir's warning on every subsurface frame (docs/stage3-display-performance.md, item 11; UTDeck's port
# item P12): a live test of tools/mir1's library before it is in an image, and a status any time.
# Made after tools/phone-debug/qtmir-texture-test.sh.
#
#   adb push out/mir1-build/libmir1server.so.53 tools/phone-debug/mir1-warning-test.sh /home/phablet/
#   adb shell 'sudo sh /home/phablet/mir1-warning-test.sh install'
#   adb shell 'sh /home/phablet/mir1-warning-test.sh restart'   # restarts Lomiri
#   adb shell 'sh /home/phablet/mir1-warning-test.sh status'    # any time
#   adb shell 'sudo sh /home/phablet/mir1-warning-test.sh remove'
#
# install: copies the patched library to /run/giuliac-mir1 (a small tmpfs of root's, mounted there
#   without noexec) and bind-mounts it over the
#   packaged one, only if both are the expected builds. Lomiri loads it at its next start. Gone
#   after a reboot. Not needed on an image that has the fix (the overlay's library is at the
#   packaged path there).
# status: which library is on disk and which one the running Lomiri has loaded, and how many
#   "wl_subsurface.visiblity" warnings Lomiri logged since it started and in the last minute.
STOCK=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
STOCK_SHA=86fec11056878dfac0e04d69fc0b256d5e5148392cfa82f564fe53b056ffe863
NEW=/home/phablet/libmir1server.so.53
NEW_SHA=5a26e7284c01fb62ca104f7873abb4d7656e33d27a98a284b32ef736a3b8cb63
RUN=/run/giuliac-mir1
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	# A copy from an earlier install: replace it (Lomiri keeps the old one mapped).
	while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
	[ "$(sha "$STOCK")" = "$STOCK_SHA" ] || { echo "packaged library is not $STOCK_SHA; stop"; exit 1; }
	[ "$(sha "$NEW")" = "$NEW_SHA" ] || { echo "$NEW is not $NEW_SHA; stop"; exit 1; }
	# /run is mounted noexec, and a bind mount keeps its source's flags, so a library copied there
	# cannot be mapped as code ("failed to map segment"; Lomiri did not start, 2026-12-02). The
	# copy gets a small tmpfs of its own, without noexec.
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=16m giuliac-mir1 "$RUN"
	install -m 644 "$NEW" "$RUN/libmir1server.so.53.new"
	mv -f "$RUN/libmir1server.so.53.new" "$RUN/libmir1server.so.53"
	mount --bind "$RUN/libmir1server.so.53" "$STOCK" || exit 1
	findmnt -no OPTIONS "$STOCK" | grep -qw noexec && { umount "$STOCK"; echo "the bind mount is noexec; stop"; exit 1; }
	# Load it once with the loader from the path Lomiri will use, so a mapping problem shows here
	# and not as a Lomiri that cannot start.
	/lib/ld-linux-aarch64.so.1 --list "$STOCK" >/dev/null ||
		{ umount "$STOCK"; echo "the loader cannot map $STOCK; unmounted, stop"; exit 1; }
	echo "mounted; restart Lomiri to load it"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart Lomiri to load the library of the image"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
	;;
status)
	pid=$(pgrep -u 32011 -x lomiri | head -1)
	[ -n "$pid" ] || { echo "Lomiri is not running"; exit 1; }
	since=$(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)
	echo "lomiri pid $pid, started $since"
	case "$(sha "$STOCK")" in
	"$NEW_SHA") what="patched" ;;
	"$STOCK_SHA") what="packaged" ;;
	*) what="unknown" ;;
	esac
	mountpoint -q "$STOCK" && how=", bind-mounted" || how=""
	echo "library on disk: $what ($(sha "$STOCK" | cut -c1-8)$how)"
	# What the running process mapped (a restart is needed after install/remove).
	ino=$(stat -L -c %i "$STOCK")
	grep "libmir1server.so.53" /proc/$pid/maps | awk '{print $5}' | sort -u | while read i; do
		[ "$i" = "$ino" ] && echo "loaded: the file now on disk" || echo "loaded: another file (inode $i); restart Lomiri"
	done
	printf 'subsurface warnings: %s since start, %s in the last minute\n' \
		"$(journalctl --user _PID="$pid" --no-pager -o cat 2>/dev/null | grep -c 'wl_subsurface.visiblity')" \
		"$(journalctl --user _PID="$pid" --since -60s --no-pager -o cat 2>/dev/null | grep -c 'wl_subsurface.visiblity')"
	echo "rss $(awk '/^VmRSS/ {print $2 " kB"}' /proc/$pid/status)"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
