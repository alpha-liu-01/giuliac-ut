#!/bin/sh
# Record a GNSS (satellite positioning) attempt without the computer (docs/stage4-hardware.md,
# item 5). Run on the phone as phablet (passwordless sudo, development images), with
# gnss-monitor.qml next to it:
#   systemd-run --user --unit=giuliac-gnss-capture sh /home/phablet/gnss-capture.sh [SECONDS]
# systemd-run keeps it running after the USB cable is pulled. It holds a positioning session
# for SECONDS (600) and saves, in /home/phablet/gnss-capture/:
# - monitor.log: one line per second from gnss-monitor.qml (fix or not, accuracy; no coordinates);
# - satellites.log: the satellite sentences (GSV: satellites in view, elevation, azimuth,
#   signal strength; no position) from lomiri-location-service's log (it logs them only with
#   GLOG_v set, see the item 5 notes);
# - hal.log: the GNSS HAL's and xtra-daemon's logcat lines (logcat's buffer rotates within
#   minutes, so it is captured live);
# - net.log: xtra-daemon's network connections, sampled every 2 s.
# The service log, which can hold positions, stays on the phone.
secs=${1:-600}
dir=$(dirname "$(readlink -f "$0")")
out=/home/phablet/gnss-capture
rm -rf "$out"
mkdir -p "$out"
export XDG_RUNTIME_DIR=/run/user/$(id -u)
start=$(date '+%Y-%m-%d %H:%M:%S')
echo "start $start, $secs s" > "$out/info.txt"

sudo sh -c "lxc-attach -n android -- /system/bin/logcat -b main,system -v threadtime 2>/dev/null |
	grep --line-buffered -i -E 'gnss-aidl-service-qti|xtra|LocSvc|ubuntu_application_gps' |
	grep --line-buffered -v -E 'gnssNmeaCb|gnssSvStatusCb' > $out/hal.log" &
(
	end=$(($(date +%s) + secs))
	while [ "$(date +%s)" -lt "$end" ]; do
		sudo ss -tunp 2>/dev/null | grep -E 'xtra|loc_|gnss' | sed "s/^/$(date +%T) /"
		sleep 2
	done
) > "$out/net.log" &
netpid=$!

QT_QPA_PLATFORM=minimal QT_SELECT=qt5 timeout "$secs" qmlscene "$dir/gnss-monitor.qml" \
	> "$out/monitor.log" 2>&1
wait $netpid
# [l]ogcat: the pattern must not match this pkill's own command line
sudo pkill -f "/system/bin/[l]ogcat -b main,system -v threadtime"
sudo chown "$(id -u):$(id -g)" "$out/hal.log"

# The satellite sentences (no position in them), with the time of each log line
journalctl -u lomiri-location-service --since "$start" --no-pager -o short-iso 2>/dev/null |
	grep -E '\$G[PLAB]GSV' | sed -E 's/^([0-9T:-]{19}).*(\$G[PLAB]GSV[^*]*).*/\1 \2/' > "$out/satellites.log"
echo "end $(date '+%Y-%m-%d %H:%M:%S')" >> "$out/info.txt"
grep -m1 "first fix" "$out/monitor.log" >> "$out/info.txt" || echo "no fix" >> "$out/info.txt"
