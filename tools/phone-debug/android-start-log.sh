#!/bin/sh
# Starts Waydroid's Android and records its log until it is ready, or what it waits for if it is not:
#   sudo sh android-start-log.sh [SECONDS]
# The results are in /tmp/android-start/. The log names the installed apps; look at it before you share it.
set -eu
[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
LIMIT=${1:-110}
U=${SUDO_USER:-phablet}
RUN=/run/user/$(id -u "$U")
DATA=$(getent passwd "$U" | cut -d: -f6)/.local/share/waydroid/data
OUT=/tmp/android-start
user() { runuser -u "$U" -- env XDG_RUNTIME_DIR="$RUN" DBUS_SESSION_BUS_ADDRESS="unix:path=$RUN/bus" "$@"; }
if user waydroid status 2>/dev/null | grep -q '^Session:.*RUNNING'; then
	echo "Android is running. Stop it first: waydroid session stop" >&2
	exit 1
fi
mkdir -p "$OUT"
# What the starts of today left behind: hangs and crashes of the system itself
find "$DATA/anr" "$DATA/tombstones" "$DATA/system/dropbox" -type f -mmin -240 -exec ls -l --time-style=full-iso {} + >"$OUT/left-behind.txt" 2>/dev/null || true
mkdir -p "$OUT/left-behind"
find "$DATA/anr" "$DATA/system/dropbox" -type f -mmin -240 \( -name '*system_server*' -o -name 'anr_*' -o -name 'trace*' -o -name 'SYSTEM_*' \) \
	-exec cp {} "$OUT/left-behind/" \; 2>/dev/null || true
since=$(date '+%Y-%m-%d %H:%M:%S')
user systemctl --user start --no-block waydroid-session.service
echo "Android is starting. This takes up to $LIMIT s."
n=0
until user waydroid status 2>/dev/null | grep -q '^Container:.*RUNNING'; do n=$((n + 1)); [ $n -lt 40 ] || break; sleep 0.5; done
waydroid shell -- logcat -v threadtime -b main,system,crash,events >"$OUT/logcat.txt" 2>&1 &
log=$!
start=$(date +%s)
ready=
while [ $(($(date +%s) - start)) -lt "$LIMIT" ]; do
	if user journalctl --user -q --since "$since" -u waydroid-session --no-pager | grep -q 'is ready'; then ready=1; break; fi
	sleep 2
done
echo "$([ $ready ] && echo ready || echo NOT ready) after $(($(date +%s) - start)) s" | tee "$OUT/result.txt"
if [ ! $ready ]; then
	cat >"$DATA/local/tmp/android-start.sh" <<'END'
getprop
echo "=== processes"; ps -A -o PID,PPID,S,ETIME,WCHAN:20,NAME
p=$(pidof system_server)
echo "=== system_server: $p"
[ -z "$p" ] || timeout 15 debuggerd -j "$p" || timeout 15 debuggerd -b "$p"
echo "=== memory"; cat /proc/meminfo /proc/pressure/memory 2>/dev/null
END
	waydroid shell -- sh /data/local/tmp/android-start.sh >"$OUT/state.txt" 2>&1 || true
	rm "$DATA/local/tmp/android-start.sh"
fi
sleep 3
kill $log 2>/dev/null || true
chown -R "$U" "$OUT"
echo "Results: $OUT"
