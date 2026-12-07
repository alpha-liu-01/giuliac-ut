#!/bin/sh
# adb, MTP and USB networking lost until the USB mode is changed (docs/stage4-hardware.md, item 19):
# a live test of usb-moded binding the gadget again by itself, with the patch offered to UBports'
# usb-moded packaging (1007-worker-bind-the-gadget-again-when-the-kernel-unbinds-it.patch), in place
# of usb-recheck.py's binder. Made after tools/phone-debug/adbd-usb-fix-test.sh.
#
#   scp <build>/usr/sbin/usb_moded tools/phone-debug/usbmoded-rebind-test.sh phablet@<phone>:/tmp/
#   (/tmp is a tmpfs on the phone: nothing is written to its storage)
#   sudo sh /tmp/usbmoded-rebind-test.sh install
#   sudo sh /tmp/usbmoded-rebind-test.sh crash     # adbd killed with SIGSEGV; systemd starts it again
#   sudo sh /tmp/usbmoded-rebind-test.sh restart   # adbd restarted outside usb-moded
#   sudo sh /tmp/usbmoded-rebind-test.sh unbind    # the gadget unbound by hand
#   sudo sh /tmp/usbmoded-rebind-test.sh stop      # adbd stopped: usb-moded should give up after 10 s
#   sudo sh /tmp/usbmoded-rebind-test.sh softdisc  # the data line dropped for 2 s with the cable still
#                                                  # powered, as at a host suspend or a host side reset
#   sudo sh /tmp/usbmoded-rebind-test.sh switch    # a mode change away and back, as a user does it
#   sh /tmp/usbmoded-rebind-test.sh status         # any time
#   sudo sh /tmp/usbmoded-rebind-test.sh remove    # back to the image's files; or reboot
#
# install: checks that usb_moded and usb-recheck.py are the image's, then copies the usb-moded build
#   and a copy of usb-recheck.py whose gadget binder is not started (its late cable replay, item 1,
#   still runs) to /run/giuliac-usbmoded (a small tmpfs of root's), bind-mounts both over the image's
#   files and restarts giuliac-usb-recheck.service and usb-moded.service. USB drops for a moment while
#   usb-moded starts again; run this over SSH on Wi-Fi. Gone after a reboot.
# crash, restart, unbind, stop: run from a transient unit, so they finish when USB goes.
# stop: afterwards adbd is started again and the gadget bound by hand, since nothing reports that
#   adbd is ready once usb-moded has given up.
MODED=/usr/sbin/usb_moded
MODED_STOCK=9f526143b35658524967c1e0813e8086b3ca6239c96d748d2facf5fce908e2f0
MODED_NEW_SHA=91a8ea88a59e88df379e98f509b202f79ae7b3e7d5d595338989bc41b3443fa0
RECHECK=/usr/libexec/giuliac/usb-recheck.py
RECHECK_STOCK=91d7bea8157ea9f2d64a7cd74362acaf961cca337b69ff625aead8b4336dd6dd
BINDER_LINE='    threading.Thread(target=binder, daemon=True).start()'
SRC=/tmp
RUN=/run/giuliac-usbmoded
G=/sys/kernel/config/usb_gadget/g1
UDC_NAME=a600000.dwc3
sha() { sha256sum < "$1" | cut -d' ' -f1; }
root() { [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }; }
unmount_all() {
	while mountpoint -q "$MODED"; do umount -l "$MODED"; done
	while mountpoint -q "$RECHECK"; do umount -l "$RECHECK"; done
}
mode() { /usr/sbin/usb_moded_util -q 2>/dev/null | sed -n 's/^mode = //p'; }
state() {
	echo "$(date +%T.%N | cut -c1-12) mode=$(mode)" \
		"usb_online=$(cat /sys/class/power_supply/usb/online 2>/dev/null)" \
		"UDC=$(cat "$G/UDC" 2>/dev/null)" \
		"udc_state=$(cat /sys/class/udc/$UDC_NAME/state 2>/dev/null)" \
		"adbd=$(systemctl show -p MainPID --value adbd.service)"
}
case "${1:-status}" in
install)
	root
	unmount_all
	[ "$(sha "$MODED")" = "$MODED_STOCK" ] || { echo "$MODED is not the image's build $MODED_STOCK; stop"; exit 1; }
	[ "$(sha "$RECHECK")" = "$RECHECK_STOCK" ] || { echo "$RECHECK is not the image's $RECHECK_STOCK; stop"; exit 1; }
	[ "$(sha "$SRC/usb_moded")" = "$MODED_NEW_SHA" ] || { echo "$SRC/usb_moded is not $MODED_NEW_SHA; stop"; exit 1; }
	[ "$(grep -cxF "$BINDER_LINE" "$RECHECK")" = 1 ] || { echo "the binder line is not in $RECHECK once; stop"; exit 1; }
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,size=8m giuliac-usbmoded "$RUN"
	install -m 755 "$SRC/usb_moded" "$RUN/usb_moded"
	awk -v l="$BINDER_LINE" '$0 == l { print "    pass  # binder off: usb-moded binds the gadget in this test"; next } { print }' \
		"$RECHECK" > "$RUN/usb-recheck.py"
	chmod 755 "$RUN/usb-recheck.py"
	mount --bind "$RUN/usb_moded" "$MODED" || exit 1
	mount --bind "$RUN/usb-recheck.py" "$RECHECK" || { unmount_all; exit 1; }
	/lib/ld-linux-aarch64.so.1 --list "$MODED" >/dev/null || { unmount_all; echo "the loader cannot map $MODED; unmounted, stop"; exit 1; }
	systemctl restart giuliac-usb-recheck.service
	systemctl restart usb-moded.service
	sleep 3
	echo "installed; $(state)"
	;;
restart)
	root
	echo "restart: $(state)"
	systemd-run -q --no-block --unit=giuliac-adbd-restart systemctl restart adbd.service
	;;
crash)
	root
	echo "crash: $(state)"
	systemd-run -q --no-block --unit=giuliac-adbd-crash systemctl kill -s SEGV --kill-whom=main adbd.service
	;;
unbind)
	root
	echo "unbind: $(state)"
	systemd-run -q --no-block --unit=giuliac-usb-unbind sh -c "echo > $G/UDC"
	;;
stop)
	root
	echo "stop: $(state)"
	systemd-run -q --no-block --unit=giuliac-adbd-stop systemctl stop adbd.service
	sleep 12
	echo "after 12 s: $(state)"
	systemctl start adbd.service
	sleep 2
	echo "$UDC_NAME" > "$G/UDC"
	sleep 1
	echo "adbd started and the gadget bound by hand: $(state)"
	;;
softdisc)
	root
	echo "softdisc: $(state)"
	systemd-run -q --no-block --unit=giuliac-usb-softdisc sh -c \
		"echo disconnect > /sys/class/udc/$UDC_NAME/soft_connect; sleep 2; echo connect > /sys/class/udc/$UDC_NAME/soft_connect"
	sleep 3
	echo "after 3 s: $(state)"
	;;
switch)
	root
	m=$(mode)
	echo "switch from $m: $(state)"
	/usr/sbin/usb_moded_util -s charging_only >/dev/null
	sleep 4
	echo "charging_only: $(state)"
	/usr/sbin/usb_moded_util -s "$m" >/dev/null
	sleep 4
	echo "back to $m: $(state)"
	;;
status)
	for f in "$MODED" "$RECHECK"; do
		case "$(sha "$f")" in
		"$MODED_NEW_SHA") what="patched" ;;
		"$MODED_STOCK"|"$RECHECK_STOCK") what="image" ;;
		*) what="other ($(sha "$f" | cut -c1-8))" ;;
		esac
		mountpoint -q "$f" && how=", bind-mounted" || how=""
		echo "$(basename "$f"): $what$how"
	done
	state
	m=$(systemctl show -p MainPID --value usb-moded.service)
	w=$(systemctl show -p MainPID --value giuliac-usb-recheck.service)
	j=$(journalctl _PID="$m" --no-pager)
	echo "usb-moded (pid $m):" \
		"$(echo "$j" | grep -c 'gadget was unbound outside usb-moded') unbinds seen," \
		"$(echo "$j" | grep -c 'gadget bound again') bound again," \
		"$(echo "$j" | grep -c 'gadget could not be bound again') given up;" \
		"watcher binds: $(journalctl _PID="$w" --no-pager | grep -c 'bound it again')"
	;;
remove)
	root
	unmount_all
	systemctl restart giuliac-usb-recheck.service
	systemctl restart usb-moded.service
	sleep 3
	echo "removed: usb_moded $(sha "$MODED" | cut -c1-8), usb-recheck.py $(sha "$RECHECK" | cut -c1-8); $(state)"
	;;
*)
	echo "usage: $0 install|crash|restart|unbind|stop|softdisc|switch|status|remove"; exit 1 ;;
esac
