#!/bin/sh
# Stops and starts Waydroid's Android several times and says how long each start took: sh android-starts.sh [TIMES]
# As the phone's user, without sudo. A start that is not ready after 60 s counts as failed. Android's apps are closed.
set -eu
TIMES=${1:-10}
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}"
failed=0 i=0
while [ $i -lt "$TIMES" ]; do
	i=$((i + 1))
	waydroid session stop >/dev/null 2>&1 || true
	n=0
	while systemctl --user is-active -q waydroid-session.service || waydroid status 2>/dev/null | grep -q '^Session:.*RUNNING'; do
		n=$((n + 1)); [ $n -lt 40 ] || { echo "Android did not stop"; exit 1; }
		sleep 0.5
	done
	sleep 2
	systemctl --user reset-failed waydroid-session.service 2>/dev/null || true
	start=$(date +%s)
	systemctl --user start --no-block waydroid-session.service
	while :; do
		took=$(($(date +%s) - start))
		[ "$(systemctl --user show -p ActiveState --value waydroid-session.service)" != active ] || { echo "start $i: ready after $took s"; break; }
		[ $took -lt 60 ] || { echo "start $i: NOT READY after $took s"; failed=$((failed + 1)); break; }
		sleep 1
	done
done
echo "$TIMES starts, $failed failed"
