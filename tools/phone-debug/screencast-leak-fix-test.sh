#!/bin/sh
# The system compositor's GPU memory leak on every screen capture session
# (docs/utcapture-port-items.md, item C1): a live test of mir-android2-platform-0003 and mir1-0006
# before they are in an image. Made after tools/phone-debug/mir1-warning-test.sh.
#
#   adb push <build>/libmir1server.so.53 <build>/graphics-android2.so.16 \
#       tools/phone-debug/screencast-leak-fix-test.sh tools/phone-debug/screencast-leak-test.sh /home/phablet/
#   adb shell 'sudo sh /home/phablet/screencast-leak-fix-test.sh install'
#   adb shell 'sudo sh /home/phablet/screencast-leak-fix-test.sh restart'   # restarts LightDM: the
#                                                                          # system compositor and Lomiri
#   adb shell 'sh /home/phablet/screencast-leak-fix-test.sh status'         # any time
#   adb shell 'bash /home/phablet/screencast-leak-test.sh 20 normal full'
#   adb shell 'sudo sh /home/phablet/screencast-leak-fix-test.sh remove'    # then restart, or reboot
#
# install: copies both builds to /run/giuliac-c1 (a small tmpfs of root's, without noexec: /run is
#   noexec and a bind mount keeps its source's flags) and bind-mounts them over the image's files,
#   only if all four are the expected builds. The system compositor and Lomiri load them at their
#   next start. Gone after a reboot.
# restart: restarts LightDM, which starts the system compositor (lomiri-system-compositor) and
#   Lomiri again. Every app closes.
# status: which builds are on disk, the compositor's start time and its GPU memory by type.
LIB=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
LIB_STOCK=f83c989fb646b013ea2c89b49b0e80132d93a9f136fd2e6bc594b4b96e0891b7
LIB_NEW_SHA=a78ef364abc2d4e523bc133debc9a23fd82f81147c8a55aacb0eebb33eb54052
PLAT=/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16
PLAT_STOCK=fc921e4d5894feb3ba4f794483c664e353230ee221ed17f051815b7287984dd0
PLAT_NEW_SHA=6191ef13217f29eaf4bdf83ee776cdd0db787f77bdd9f907ea0411294c55fb49
HOME_DIR=/home/phablet
RUN=/run/giuliac-c1
sha() { sha256sum < "$1" | cut -d' ' -f1; }
unmount_all() {
	while mountpoint -q "$LIB"; do umount -l "$LIB"; done
	while mountpoint -q "$PLAT"; do umount -l "$PLAT"; done
}
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	unmount_all
	[ "$(sha "$LIB")" = "$LIB_STOCK" ] || { echo "$LIB is not the image's build $LIB_STOCK; stop"; exit 1; }
	[ "$(sha "$PLAT")" = "$PLAT_STOCK" ] || { echo "$PLAT is not the image's build $PLAT_STOCK; stop"; exit 1; }
	[ "$(sha "$HOME_DIR/libmir1server.so.53")" = "$LIB_NEW_SHA" ] || { echo "$HOME_DIR/libmir1server.so.53 is not $LIB_NEW_SHA; stop"; exit 1; }
	[ "$(sha "$HOME_DIR/graphics-android2.so.16")" = "$PLAT_NEW_SHA" ] || { echo "$HOME_DIR/graphics-android2.so.16 is not $PLAT_NEW_SHA; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=16m giuliac-c1 "$RUN"
	install -m 644 "$HOME_DIR/libmir1server.so.53" "$RUN/libmir1server.so.53"
	install -m 644 "$HOME_DIR/graphics-android2.so.16" "$RUN/graphics-android2.so.16"
	mount --bind "$RUN/libmir1server.so.53" "$LIB" || exit 1
	mount --bind "$RUN/graphics-android2.so.16" "$PLAT" || { unmount_all; exit 1; }
	for f in "$LIB" "$PLAT"; do
		findmnt -no OPTIONS "$f" | grep -qw noexec && { unmount_all; echo "$f is mounted noexec; unmounted, stop"; exit 1; }
	done
	# Load both once with the loader from the paths the compositor uses, so a mapping problem
	# shows here and not as a compositor that cannot start.
	for f in "$LIB" "$PLAT"; do
		/lib/ld-linux-aarch64.so.1 --list "$f" >/dev/null ||
			{ unmount_all; echo "the loader cannot map $f; unmounted, stop"; exit 1; }
	done
	echo "mounted; restart LightDM to load them"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	unmount_all
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; restart LightDM (or reboot) to load the image's builds"
	;;
restart)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	systemctl restart lightdm.service && echo "LightDM restarted"
	;;
status)
	for f in "$LIB" "$PLAT"; do
		case "$(sha "$f")" in
		"$LIB_NEW_SHA"|"$PLAT_NEW_SHA") what="patched" ;;
		"$LIB_STOCK"|"$PLAT_STOCK") what="image" ;;
		*) what="unknown" ;;
		esac
		mountpoint -q "$f" && how=", bind-mounted" || how=""
		echo "$(basename "$f") on disk: $what ($(sha "$f" | cut -c1-8)$how)"
	done
	p=$(pgrep -f '^lomiri-system-compositor' | head -1)
	[ -n "$p" ] || { echo "the system compositor is not running"; exit 1; }
	echo "system compositor pid $p, started $(ps -o lstart= -p "$p")"
	k=/sys/class/kgsl/kgsl/proc/$p
	for m in egl_image renderbuffer gl command egl_surface; do
		printf '  %-13s %10s\n' "$m" "$(cat "$k/memtype/$m" 2>/dev/null || echo 0)"
	done
	printf '  %-13s %10s\n' imported_mem "$(cat "$k/imported_mem")"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
