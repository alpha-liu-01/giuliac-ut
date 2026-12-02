#!/bin/sh
# Xwayland with a libhybris glamor backend and DRI3 (docs/stage3-display-performance.md, items 19
# and 20; UTDeck's port item P7): a live test of tools/xwayland's build before it is in an image,
# and a status any time. Made after tools/phone-debug/mir1-warning-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/xwayland-live3/Xwayland \
#       tools/phone-debug/xwayland-hybris-test.sh phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/xwayland-hybris-test.sh install'
#   $SSH 'sh /home/phablet/xwayland-hybris-test.sh restart'   # restarts Lomiri, if Xwayland runs
#   $SSH 'sh -s status' < tools/phone-debug/xwayland-hybris-test.sh          # any time
#   $SSH 'python3 -I - :0' < tools/phone-debug/xwayland-dri3-probe.py        # DRI3 itself
#   $SSH 'python3 -I - :0 --opaque 20' < tools/phone-debug/xwayland-dri3-probe.py  # depth 24 opaque
#   $SSH -t 'sudo sh /home/phablet/xwayland-hybris-test.sh remove'
#
# install: copies the patched Xwayland to /run/giuliac-xwayland (a small tmpfs of root's, mounted
#   there without noexec, as /run is noexec) and bind-mounts it over /usr/bin/Xwayland, only if
#   both are the expected builds: on disk the packaged one, or image 612d5204's (the backend
#   without opaque depth-24 window buffers; 2026-12-02). Unless the installed deviceinfo already
#   says "XwaylandShm: false" (it does from image 612d5204 on), also bind-mounts a copy of it
#   with that line over it, so UBports' wrapper (/usr/libexec/Xwayland.lomiri) no longer adds
#   -shm and the new backend is used. Lomiri starts Xwayland when an X11 program
#   first connects to :0, and it then runs until Lomiri stops: Mir's window manager stays
#   connected, so -terminate never ends it, and it ignores SIGTERM (it inherits a signal mask
#   from the Mir thread that starts it; found 2026-12-02). So if an Xwayland is running, Lomiri
#   has to be restarted (restart) for the next one to be the new one. Gone after a reboot.
# remove: unmounts both; the next Xwayland is the packaged one, with -shm (a running one stays
#   until Lomiri restarts).
# restart: restarts Lomiri (the session's apps close).
# status: which Xwayland and deviceinfo are on disk; the running Xwayland (if any): its options,
#   which binary it runs, whether it draws on the GPU (libhybris' and Adreno's libraries mapped);
#   its glamor messages since boot (including refused client buffers); GPU page faults.
STOCK=/usr/bin/Xwayland
STOCK_SHA=1fd212e3350847b6672ecf12da035df434566a78c4b50096fb233b19324152ab
# Image 612d5204's: patches 0001 and 0002, every buffer BGRA_8888.
IMAGE_SHA=6fe3d31557f6bff148a998392e9d9c7b17479b73244e4121d5a258d5311b4802
NEW=/home/phablet/Xwayland
NEW_SHA=9c7cc4f50c1391be8239b512527fa1bb4ab357773f9a4fe7fdf34b27e1cc9813
DI=/etc/deviceinfo/devices/OP5D2BL1.yaml
RUN=/run/giuliac-xwayland
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	# Copies from an earlier install: replace them.
	while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
	while mountpoint -q "$DI"; do umount -l "$DI"; done
	case "$(sha "$STOCK")" in
	"$STOCK_SHA"|"$IMAGE_SHA") ;;
	*) echo "$STOCK is neither the packaged Xwayland nor image 612d5204's; stop"; exit 1 ;;
	esac
	[ "$(sha "$NEW")" = "$NEW_SHA" ] || { echo "$NEW is not $NEW_SHA; stop"; exit 1; }
	[ -f "$DI" ] || { echo "no $DI; stop"; exit 1; }
	di_mount=yes
	if [ "$(device-info get XwaylandShm 2>/dev/null)" = false ]; then
		di_mount=no
	elif grep -q XwaylandShm "$DI"; then
		echo "$DI sets XwaylandShm, but not to false; stop"; exit 1
	fi
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=16m giuliac-xwayland "$RUN"
	install -m 755 "$NEW" "$RUN/Xwayland.new"
	mv -f "$RUN/Xwayland.new" "$RUN/Xwayland"
	if [ "$di_mount" = yes ]; then
		{ cat "$DI"; echo "  # Live test (tools/phone-debug/xwayland-hybris-test.sh): glamor on libhybris, not -shm."; \
		  echo "  XwaylandShm: false"; } > "$RUN/deviceinfo.yaml"
		chmod 644 "$RUN/deviceinfo.yaml"
	fi
	mount --bind "$RUN/Xwayland" "$STOCK" || exit 1
	findmnt -no OPTIONS "$STOCK" | grep -qw noexec && { umount "$STOCK"; echo "the bind mount is noexec; stop"; exit 1; }
	# Load it once with the loader, so a mapping problem shows here and not as X11 programs
	# that cannot start.
	/lib/ld-linux-aarch64.so.1 --list "$STOCK" >/dev/null ||
		{ umount "$STOCK"; echo "the loader cannot map $STOCK; unmounted, stop"; exit 1; }
	if [ "$di_mount" = yes ]; then
		mount --bind "$RUN/deviceinfo.yaml" "$DI" || { umount "$STOCK"; exit 1; }
		[ "$(device-info get XwaylandShm 2>/dev/null)" = false ] ||
			{ umount "$DI"; umount "$STOCK"; echo "device-info does not read XwaylandShm: false; unmounted, stop"; exit 1; }
	fi
	echo "mounted; the next Xwayland Lomiri starts is the new one, without -shm"
	pgrep -x Xwayland >/dev/null && echo "an Xwayland is running now: it stays the old one until Lomiri restarts (restart)"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
	while mountpoint -q "$DI"; do umount -l "$DI"; done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	echo "unmounted; the next Xwayland is the one on disk again (the packaged one with -shm, or the image's)"
	pgrep -x Xwayland >/dev/null && echo "an Xwayland is running now: it stays the new one until Lomiri restarts (restart)"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted; it starts Xwayland on the next X11 connection"
	;;
status)
	case "$(sha "$STOCK")" in
	"$NEW_SHA") what="patched" ;;
	"$IMAGE_SHA") what="image 612d5204's" ;;
	"$STOCK_SHA") what="packaged" ;;
	*) what="unknown" ;;
	esac
	mountpoint -q "$STOCK" && how=", bind-mounted" || how=""
	echo "Xwayland on disk: $what ($(sha "$STOCK" | cut -c1-8)$how)"
	shm=$(device-info get XwaylandShm 2>/dev/null) || shm="not set"
	echo "device-info XwaylandShm: $shm"
	pid=$(pgrep -x Xwayland | head -1)
	if [ -z "$pid" ]; then
		echo "Xwayland: not running (Lomiri starts it when an X11 program connects to :0)"
	else
		echo "Xwayland: pid $pid, since $(ps -o lstart= -p "$pid"), options: $(tr '\0' ' ' < /proc/$pid/cmdline | cut -d' ' -f2-)"
		ino=$(stat -L -c %i "$STOCK")
		[ "$(stat -L -c %i /proc/$pid/exe 2>/dev/null)" = "$ino" ] && echo "  runs: the file now on disk" ||
			echo "  runs: another file (it started before an install or remove)"
		if grep -q libGLESv2_adreno /proc/$pid/maps 2>/dev/null; then
			echo "  draws: on the GPU (libhybris and Adreno's GLES mapped)"
		else
			echo "  draws: with the CPU (no GLES driver mapped)"
		fi
		echo "  rss $(awk '/^VmRSS/ {print $2 " kB"}' /proc/$pid/status), kgsl maps $(grep -c kgsl /proc/$pid/maps)"
	fi
	echo "Xwayland's glamor and DRI3 messages since boot (last 10):"
	journalctl --user -b _COMM=Xwayland --no-pager -o short-monotonic 2>/dev/null |
		grep -iE "glamor|hybris|dri3|refusing|EGL|GLES|Fatal|falling back" | tail -10 | sed 's/^/  /'
	printf 'kernel log: GPU page faults %s, GPU hang %s (kernel ring only)\n' \
		"$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')" "$(dmesg 2>/dev/null | grep -c 'GPU hang')"
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
