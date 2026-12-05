#!/bin/sh
# adb, MTP and USB networking lost until the USB mode is changed by hand (docs/stage4-hardware.md,
# item 19): a live test of tools/adbd's patches and usb-recheck.py's gadget binding before they are
# in an image. Made after tools/phone-debug/screencast-leak-fix-test.sh.
#
#   scp out/adbd-build/adbd overlay/system/usr/libexec/giuliac/usb-recheck.py \
#       tools/phone-debug/adbd-usb-fix-test.sh phablet@<phone>:/home/phablet/
#   (scp, not adb push: the packaged adbd can crash on a push)
#   sudo sh /home/phablet/adbd-usb-fix-test.sh install
#   sudo sh /home/phablet/adbd-usb-fix-test.sh watch     # records the USB state to /run/giuliac-usb-watch.log
#   sudo sh /home/phablet/adbd-usb-fix-test.sh restart   # restarts adbd outside usb-moded: adb drops
#                                                        # and should come back by itself
#   sudo sh /home/phablet/adbd-usb-fix-test.sh crash     # adbd killed with SIGSEGV, as in the crashes
#   sudo sh /home/phablet/adbd-usb-fix-test.sh unbind    # the gadget unbound, as at a disconnect
#   sh /home/phablet/adbd-usb-fix-test.sh status         # any time
#   sudo sh /home/phablet/adbd-usb-fix-test.sh remove    # then reboot, or change the USB mode
#
# install: copies the adbd build and usb-recheck.py to /run/giuliac-adbd (a small tmpfs of root's,
#   without noexec: /run is noexec and a bind mount keeps its source's flags) and bind-mounts them
#   over the image's files, only if all four are the expected ones, then restarts
#   giuliac-usb-recheck.service (the watcher; nothing else) so it runs the new script. adbd loads
#   the build at its next start (restart, or a USB mode change). Gone after a reboot.
# restart, crash, unbind: run from a transient unit, so they finish when USB (and this adb session)
#   goes; the watcher should bring it back within a few seconds.
# watch: a transient unit that writes a line whenever usb-moded's mode, the "usb" supply's online,
#   the Type-C partner, the gadget's controller, the controller's state or adbd's process changes.
ADBD=/usr/bin/adbd
ADBD_STOCK=794973fa9732ad1ec16d48f030907158857bcf6b79739d654e686848e84e8d4b
ADBD_NEW_SHA=6ecb71f9ad4886f88ac63915102dbfcc8be9defc128f1f2933a20d53afdd760c
RECHECK=/usr/libexec/giuliac/usb-recheck.py
RECHECK_STOCK=77dc89493a5f3cad09de9f3f3a47431c3dce03fdd888dbbc0318a2997aceee77
RECHECK_NEW_SHA=91d7bea8157ea9f2d64a7cd74362acaf961cca337b69ff625aead8b4336dd6dd
HOME_DIR=/home/phablet
RUN=/run/giuliac-adbd
LOG=/run/giuliac-usb-watch.log
OLD_DROPIN=/run/systemd/system/adbd.service.d/zz-giuliac-bind-gadget.conf
G=/sys/kernel/config/usb_gadget/g1
sha() { sha256sum < "$1" | cut -d' ' -f1; }
root() { [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }; }
unmount_all() {
	while mountpoint -q "$ADBD"; do umount -l "$ADBD"; done
	while mountpoint -q "$RECHECK"; do umount -l "$RECHECK"; done
}
state() {
	echo "mode=$(/usr/sbin/usb_moded_util -q 2>/dev/null | sed -n 's/^mode = //p')" \
		"usb_online=$(cat /sys/class/power_supply/usb/online 2>/dev/null)" \
		"partner=$([ -e /sys/class/typec/port0-partner ] && echo yes || echo no)" \
		"UDC=$(cat "$G/UDC" 2>/dev/null)" \
		"udc_state=$(cat /sys/class/udc/a600000.dwc3/state 2>/dev/null)" \
		"adbd=$(systemctl show -p MainPID --value adbd.service)"
}
case "${1:-status}" in
install)
	root
	# the first version of this test bound the gadget from a drop-in of adbd.service
	[ -f "$OLD_DROPIN" ] && { rm -f "$OLD_DROPIN"; systemctl daemon-reload; }
	unmount_all
	[ "$(sha "$ADBD")" = "$ADBD_STOCK" ] || { echo "$ADBD is not the image's build $ADBD_STOCK; stop"; exit 1; }
	[ "$(sha "$RECHECK")" = "$RECHECK_STOCK" ] || { echo "$RECHECK is not the image's $RECHECK_STOCK; stop"; exit 1; }
	[ "$(sha "$HOME_DIR/adbd")" = "$ADBD_NEW_SHA" ] || { echo "$HOME_DIR/adbd is not $ADBD_NEW_SHA; stop"; exit 1; }
	[ "$(sha "$HOME_DIR/usb-recheck.py")" = "$RECHECK_NEW_SHA" ] || { echo "$HOME_DIR/usb-recheck.py is not $RECHECK_NEW_SHA; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=8m giuliac-adbd "$RUN"
	install -m 755 "$HOME_DIR/adbd" "$RUN/adbd"
	install -m 755 "$HOME_DIR/usb-recheck.py" "$RUN/usb-recheck.py"
	mount --bind "$RUN/adbd" "$ADBD" || exit 1
	mount --bind "$RUN/usb-recheck.py" "$RECHECK" || { unmount_all; exit 1; }
	findmnt -no OPTIONS "$ADBD" | grep -qw noexec && { unmount_all; echo "$ADBD is mounted noexec; unmounted, stop"; exit 1; }
	/lib/ld-linux-aarch64.so.1 --list "$ADBD" >/dev/null || { unmount_all; echo "the loader cannot map $ADBD; unmounted, stop"; exit 1; }
	systemctl restart giuliac-usb-recheck.service
	echo "installed; the watcher runs the new script; adbd loads the build at its next start"
	;;
watch)
	root
	systemctl stop giuliac-usb-watch.service 2>/dev/null
	systemd-run -q --unit=giuliac-usb-watch sh "$(readlink -f "$0")" watch-loop
	echo "recording to $LOG"
	;;
watch-loop)
	prev=
	while :; do
		s=$(state)
		[ "$s" = "$prev" ] || echo "$(date +%T.%N | cut -c1-12) $s" >>"$LOG"
		prev=$s
		sleep 0.5
	done
	;;
restart)
	root
	echo "$(date +%T) restart: $(state)" >>"$LOG"
	systemd-run -q --no-block --unit=giuliac-adbd-restart systemctl restart adbd.service
	;;
crash)
	root
	echo "$(date +%T) crash: $(state)" >>"$LOG"
	systemd-run -q --no-block --unit=giuliac-adbd-crash systemctl kill -s SEGV --kill-whom=main adbd.service
	;;
unbind)
	root
	echo "$(date +%T) unbind: $(state)" >>"$LOG"
	systemd-run -q --no-block --unit=giuliac-usb-unbind sh -c "echo > $G/UDC"
	;;
status)
	for f in "$ADBD" "$RECHECK"; do
		case "$(sha "$f")" in
		"$ADBD_NEW_SHA"|"$RECHECK_NEW_SHA") what="patched" ;;
		"$ADBD_STOCK"|"$RECHECK_STOCK") what="image" ;;
		*) what="unknown" ;;
		esac
		mountpoint -q "$f" && how=", bind-mounted" || how=""
		echo "$(basename "$f") on disk: $what ($(sha "$f" | cut -c1-8)$how)"
	done
	p=$(systemctl show -p MainPID --value adbd.service)
	echo "adbd pid $p, started $(ps -o lstart= -p "$p" 2>/dev/null)"
	state
	echo "this boot: $(journalctl -b -u adbd --no-pager | grep -c 'status=11/SEGV') adbd segfaults," \
		"$(journalctl -b -t adbd --no-pager | grep -c 'pam_unix(adbd-pam-session-noninteractive:session): session opened') sync sessions opened," \
		"$(journalctl -b -t adbd --no-pager | grep -c 'pam_unix(adbd-pam-session-noninteractive:session): session closed') closed," \
		"$(journalctl -b -u giuliac-usb-recheck --no-pager | grep -c 'bound it again') gadget binds by the watcher"
	;;
remove)
	root
	systemctl stop giuliac-usb-watch.service 2>/dev/null
	[ -f "$OLD_DROPIN" ] && { rm -f "$OLD_DROPIN"; systemctl daemon-reload; }
	unmount_all
	systemctl restart giuliac-usb-recheck.service
	echo "removed (the log stays in $LOG until a reboot); the running adbd stays until its next start"
	;;
*)
	echo "usage: $0 install|watch|restart|crash|unbind|status|remove"; exit 1 ;;
esac
