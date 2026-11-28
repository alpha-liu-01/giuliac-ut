#!/bin/sh
# Stage 3, item 3: switch the panel's refresh rate live under the running Lomiri, through the
# vendor's display config service (vendor.qti.hardware.display.config.IDisplayConfig, AIDL V11:
# setActiveConfig = transaction 6, (DisplayType PRIMARY = 1, config)), and sample the panel in each
# phase with fps-panel.py. Configs on this panel: 0 = 120 Hz, 1 = 60 Hz, 2 = 90 Hz (3 = 120 Hz again).
# Run as root (sudo), the screen on and unlocked:
#   sudo sh /home/phablet/refresh-switch-test.sh
# Phases of 12 s, each started by the vibrator (n buzzes = phase n): 1 = 120, 2 = 60, 3 = 90,
# 4 = 120. Keep scrolling the app drawer through all of them. Ends on config 0 (120 Hz) whatever
# happens. Output: /home/phablet/fps-test/switch-*.txt
OUT=/home/phablet/fps-test
SVC=vendor.qti.hardware.display.config.IDisplayConfig/default
cd /home/phablet || exit 1
mkdir -p "$OUT"
call() { timeout 10 lxc-attach -n android -- /system/bin/service call $SVC "$@"; }
set_config() { echo "setActiveConfig $1: $(call 6 i32 1 i32 "$1" | tr -d '\n')"; }
buzz() {
	i=0
	while [ $i -lt "$1" ]; do
		dbus-send --system --type=method_call --dest=com.lomiri.hfd /com/lomiri/hfd \
			com.lomiri.hfd.Vibrator.vibrate "int32:150" >/dev/null 2>&1
		sleep 0.4
		i=$((i + 1))
	done
}
trap 'set_config 0; chown -R phablet:phablet "$OUT"' EXIT INT TERM
n=1
for cfg in 0 1 2 0; do
	set_config $cfg
	echo "active: $(call 5 i32 1 | tr -d '\n')"
	buzz $n
	python3 fps-panel.py 12 > "$OUT/switch-$n-cfg$cfg.txt"
	n=$((n + 1))
done
buzz 1
for f in "$OUT"/switch-*.txt; do
	echo "== $(basename "$f")"
	grep '^fps' "$f" | awk '{printf "%s ", $2}'
	echo
	sed -n '/== summary/,$p' "$f" | sed -n 2,3p
done
