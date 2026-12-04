#!/bin/sh
# MTP (docs/stage4-hardware.md, item 18; 2026-12-04): a live test of usb_f_mtp.ko (tools/build-mtp.sh)
# and the USB configuration that lets usb-moded use it, before they are in an image, and a status
# any time. Everything is in memory: the module stays loaded until the next reboot, the configuration
# is a tmpfs copy bind-mounted over the image's, and both are gone after a reboot.
# Switching USB to MTP ends the giuliac_dev USB network (ssh on 8022), so drive the test over Wi-Fi
# (ssh on port 22, the same host key):
#
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/mtp-build/usb_f_mtp.ko \
#       tools/phone-debug/mtp-test.sh phablet@10.15.19.82:/home/phablet/
#   WIFI="ssh -o UserKnownHostsFile=out/known_hosts -o HostKeyAlias=[10.15.19.82]:8022 phablet@<wlan0>"
#   $WIFI -t 'sudo sh /home/phablet/mtp-test.sh install'   # loads the module, restarts usb-moded
#   $WIFI -t 'sudo sh /home/phablet/mtp-test.sh mode mtp'  # or mtp_adb
#   python3 -I tools/phone-debug/mtp-host-test.py          # on the computer, the phone unlocked
#   $WIFI -t 'sudo sh /home/phablet/mtp-test.sh remove'    # back to giuliac_dev and the image's files
#   $WIFI 'sh -s status' < tools/phone-debug/mtp-test.sh   # any time
#
# install: loads /home/phablet/usb_f_mtp.ko (only the expected build), copies the two usb-moded files
#   the image will carry to /run/giuliac-mtp (a small tmpfs of root's) and bind-mounts them over the
#   installed ones, then restarts usb-moded so it reads them.
# mode M: asks usb-moded for mode M (mtp, mtp_adb, giuliac_dev, charging_only).
# remove: back to giuliac_dev, the bind mounts undone, usb-moded restarted. The module stays loaded
#   (usb-moded keeps its function) until the next reboot.
KO=/home/phablet/usb_f_mtp.ko
KO_SHA=8eaf3312ff2e370a558c34f190c6df90fef3815434775971cd4423379b7be877
RUN=/run/giuliac-mtp
DEV=/etc/usb-moded/90-device-specific-config.ini
DEVEL=/etc/usb-moded/91-giuliac-devel.ini
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
call() {
	m=$1
	shift
	gdbus call --system --dest com.meego.usb_moded --object-path /com/meego/usb_moded \
		--method "com.meego.usb_moded.$m" "$@" 2>&1 | sed -e "s/^('//" -e "s/',)$//"
}
kmsg() { dmesg 2>/dev/null || sudo -n dmesg 2>/dev/null; }
root() { [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }; }
case "${1:-status}" in
install)
	root
	if [ ! -e /sys/module/usb_f_mtp ]; then
		[ "$(sha256sum < "$KO" | cut -d' ' -f1)" = "$KO_SHA" ] || { echo "$KO is not $KO_SHA; stop"; exit 1; }
		insmod "$KO" || { echo "insmod failed"; exit 1; }
	fi
	echo "usb_f_mtp loaded"
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,noexec,size=1m giuliac-mtp "$RUN"
	# The image's files as the fix will change them: the MTP modes allowed and no longer hidden, and
	# UBports' default mode (mtp, 10-ubports-defaults.ini) no longer overridden
	cat >"$RUN/90-device-specific-config.ini" <<-'EOF'
	[usbmode]
	whitelist=mtp,mtp_adb,charging_only_adb,developer_mode,rndis,rndis_adb

	[configfs]
	gadget_udc_device = a600000.dwc3
	EOF
	cat >"$RUN/91-giuliac-devel.ini" <<-'EOF'
	[usbmode]
	whitelist=mtp,mtp_adb,charging_only_adb,developer_mode,rndis,rndis_adb,giuliac_dev
	EOF
	chmod 644 "$RUN"/*.ini
	mountpoint -q "$DEV" || mount --bind "$RUN/90-device-specific-config.ini" "$DEV"
	mountpoint -q "$DEVEL" || mount --bind "$RUN/91-giuliac-devel.ini" "$DEVEL"
	systemctl restart usb-moded.service && echo "usb-moded restarted with the test files"
	;;
mode)
	root
	[ -n "${2:-}" ] || { echo "mode: which one?"; exit 1; }
	call set_mode "$2"
	for i in 1 2 3 4 5 6 7 8 9 10; do
		cur=$(call mode_request)
		[ "$cur" = "$2" ] && break
		sleep 1
	done
	echo "usb-moded mode: $cur"
	;;
remove)
	root
	call set_config giuliac_dev >/dev/null
	call set_mode giuliac_dev >/dev/null
	while mountpoint -q "$DEV"; do umount -l "$DEV"; done
	while mountpoint -q "$DEVEL"; do umount -l "$DEVEL"; done
	while mountpoint -q "$RUN"; do umount -l "$RUN"; done
	systemctl restart usb-moded.service && echo "usb-moded restarted with the image's files"
	sleep 3
	/usr/libexec/giuliac/usb-dev-mode 2>/dev/null || true
	echo "usb-moded mode: $(call mode_request)"
	;;
status)
	printf 'usb_f_mtp: %s\n' "$( [ -e /sys/module/usb_f_mtp ] && echo loaded || echo "not loaded")"
	printf 'usb-moded files: %s\n' "$(mountpoint -q "$DEV" && echo "test copies (bind-mounted)" || echo "the image's")"
	echo "usb-moded mode: $(call mode_request)"
	ls -l /dev/mtp_usb 2>/dev/null || echo "/dev/mtp_usb: none"
	ls /sys/kernel/config/usb_gadget/g1/functions/ 2>/dev/null | tr '\n' ' '; echo
	echo "gadget config: $(ls /sys/kernel/config/usb_gadget/g1/configs/c.1/ 2>/dev/null | grep -vE 'MaxPower|bmAttributes|strings' | tr '\n' ' ')"
	echo "mtp-server: $(systemctl --user is-active mtp-server.service 2>/dev/null)"
	journalctl --user -u mtp-server.service -b --no-pager -o cat 2>/dev/null | tail -5 | sed 's/^/  /'
	printf 'kernel: %s oops or BUG lines, last MTP lines:\n' "$(kmsg | grep -cE 'Internal error|BUG:|Oops')"
	kmsg | grep -iE 'mtp' | tail -5 | sed 's/^/  /'
	;;
*)
	echo "usage: $0 install|mode M|remove|status"; exit 1 ;;
esac
