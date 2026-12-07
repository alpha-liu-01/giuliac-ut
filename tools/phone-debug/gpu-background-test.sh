#!/bin/sh
# GPU memory in the background (UTDeck's port item P19; docs/stage3-display-performance.md, item 12,
# 2026-12-07): a live test of Performance1's GpuBackground and GpuForeground before they are in an
# image, and a status any time. Made after tools/phone-debug/xwayland-touch-controls-test.sh; only
# the service's script changes. The files are copied to the phone's /tmp (a tmpfs), not to its
# storage.
#
#   O="-o UserKnownHostsFile=out/known_hosts -o HostKeyAlias=10.42.0.1"; P=phablet@<phone>
#   scp $O overlay/system/usr/libexec/giuliac/performance-service.py tools/phone-debug/gpu-background-test.sh $P:/tmp/
#   ssh $O $P 'sudo sh /tmp/gpu-background-test.sh install'
#   E="GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so"
#   ssh $O $P "$E python3 -I - idle 256 120" < tools/phone-debug/gpu-background-client.py   # a process with GPU memory
#   ssh $O $P 'busctl call io.github.alphaliu01.utdeck.Performance1 /io/github/alphaliu01/utdeck/Performance1 \
#       io.github.alphaliu01.utdeck.Performance1 GpuBackground auu 1 <client pid> <a game stand-in pid>'
#   ssh $O $P 'sh /tmp/gpu-background-test.sh status'    # any time
#   ssh $O $P 'sudo sh /tmp/gpu-background-test.sh remove'
#
# install: copies the new service script to /run/giuliac-p19 (a small tmpfs of root's) and
#   bind-mounts it over the installed one, only if the installed one is the image's and the new one
#   the expected file, and only while the service holds nothing (no game). Stops the service if it
#   runs, so that D-Bus starts the new one at the next call. Gone after a reboot.
# remove: stops the service (its ExecStopPost puts back "foreground" for what it left in the
#   background) and unmounts; the next call starts the image's script again.
# status: which script is in place, whether the service runs, and every process whose GPU state is
#   not "foreground".
SVC=/usr/libexec/giuliac/performance-service.py
SVC_DISK=9412cc17b5aaeb10e61cf5fb8ecba5e97ee5a144ef458b16e136f668f0c9d301
SVC_NEW=65a778ec62bbea4bf8d28a1737a42c91463a42c4eb9adc404d15b4a5dee7468d
SRC=/tmp/performance-service.py
RUN=/run/giuliac-p19
STATE=/run/giuliac-performance.json
UNIT=giuliac-performance.service
sha() { sha256sum < "$1" | cut -d' ' -f1; }
root() { [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }; }
holding() {
	[ -f "$STATE" ] || return 1
	python3 -I -c 'import json,sys; s=json.load(open(sys.argv[1])); sys.exit(0 if s.get("handle") or s.get("level", 1) != 1 or s.get("limited") or s.get("background") else 1)' "$STATE"
}
background() {
	for d in /sys/class/kgsl/kgsl/proc/*/; do
		p=$(basename "$d")
		s=$(cat "$d/state" 2>/dev/null)
		[ "$s" = foreground ] && continue
		echo "  $p $(cat /proc/$p/comm 2>/dev/null) $s reclaimed=$(cat "$d/gpumem_reclaimed") mapped=$(cat "$d/gpumem_mapped") unmapped=$(cat "$d/gpumem_unmapped")"
	done
}
case "${1:-status}" in
install)
	root
	mountpoint -q "$SVC" && { echo "$SVC already has a mount on it; remove first"; exit 1; }
	[ "$(sha "$SVC")" = "$SVC_DISK" ] || { echo "$SVC is not the image's $SVC_DISK; stop"; exit 1; }
	[ "$(sha "$SRC")" = "$SVC_NEW" ] || { echo "$SRC is not $SVC_NEW; stop"; exit 1; }
	holding && { echo "the service holds something now ($STATE): end the game first; stop"; exit 1; }
	systemctl stop "$UNIT"
	mkdir -p "$RUN"
	mountpoint -q "$RUN" || mount -t tmpfs -o mode=755,nosuid,nodev,size=1m giuliac-p19 "$RUN"
	install -m 644 "$SRC" "$RUN/performance-service.py"
	mount --bind "$RUN/performance-service.py" "$SVC" || exit 1
	echo "installed: $SVC is $(sha "$SVC"); D-Bus starts it at the next call"
	;;
remove)
	root
	systemctl stop "$UNIT"
	while mountpoint -q "$SVC"; do umount "$SVC"; done
	mountpoint -q "$RUN" && umount "$RUN"
	[ -d "$RUN" ] && rmdir "$RUN"
	echo "removed: $SVC is $(sha "$SVC")"
	echo "not in the foreground now:"; background
	;;
status)
	echo "$SVC: $(sha "$SVC") ($(mountpoint -q "$SVC" && echo "bind mount" || echo "the image's"))"
	echo "$UNIT: $(systemctl is-active "$UNIT")"
	[ -f "$STATE" ] && echo "$STATE: $(cat "$STATE")"
	echo "not in the foreground:"; background
	echo "the service's lines in the last 10 minutes:"
	journalctl -u "$UNIT" --since -10min --no-pager -o cat 2>/dev/null | tail -30
	;;
*)
	echo "usage: $0 install|remove|status"; exit 1
	;;
esac
