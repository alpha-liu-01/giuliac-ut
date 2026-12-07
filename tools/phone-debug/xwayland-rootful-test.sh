#!/bin/sh
# A rootful Xwayland with an app id, fullscreen without a viewport, and its window shown and
# hidden on request (docs/stage3-display-performance.md, items 19 and 20; UTDeck's port item P18
# and its addition): a live test of tools/xwayland's build (xwayland-0008) before it is in an
# image. It runs beside Lomiri's own Xwayland (:0), which it does not touch: nothing on disk
# changes and Lomiri is not restarted. Run as phablet:
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -o HostKeyAlias=10.42.0.1 phablet@PHONE"
#   $SSH 'mkdir -p /tmp/giuliac-rootful'
#   scp -o UserKnownHostsFile=out/known_hosts -o HostKeyAlias=10.42.0.1 out/xwayland-build/Xwayland \
#       phablet@PHONE:/tmp/giuliac-rootful/Xwayland
#   $SSH 'sh -s start' < tools/phone-debug/xwayland-rootful-test.sh       # hidden, UTDeck's app id
#   $SSH 'HIDDEN=0 sh -s start' < tools/phone-debug/xwayland-rootful-test.sh   # shown at its start
#   $SSH 'python3 -I - :51 watch:5 show:10 hide:10' < tools/phone-debug/x11-rootful-show-test.py
#   $SSH 'sh -s status' < tools/phone-debug/xwayland-rootful-test.sh
#   $SSH 'sh -s stop' < tools/phone-debug/xwayland-rootful-test.sh        # ends it, removes the files
#
# start: checks that /tmp/giuliac-rootful/Xwayland (/tmp is a tmpfs here) is the expected build
#   and that :51 is free, then starts it as a transient user unit (giuliac-rootful-xwayland), so
#   its lines are in the journal: "Xwayland :51 -geometry 2780x1264 -fullscreen", as UTDeck
#   starts its own, with EGL_PLATFORM=wayland (as Lomiri's wrapper sets it on this phone),
#   XWAYLAND_HIDDEN=$HIDDEN (default 1) and XWAYLAND_APP_ID=$APP (default UTDeck's,
#   utdeck.alphaliu01_utdeck).
# stop: stops the unit (SIGTERM ends the server) and removes /tmp/giuliac-rootful.
# status: the unit, the binary it runs, its "XWAYLAND:" lines and other errors, Lomiri's lines
#   about apps it does not know (a window whose app id it cannot place), GPU page faults.
NEW=/tmp/giuliac-rootful/Xwayland
NEW_SHA=590527b3440ff8b61908127638bb7896ca1418a3d7887f9386e5e20633e7b98f
UNIT=giuliac-rootful-xwayland
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
sha() { sha256sum < "$1" | cut -d' ' -f1; }
case "${1:-status}" in
start)
	[ "$(id -u)" = 32011 ] || { echo "run as phablet"; exit 1; }
	[ -f "$NEW" ] && [ "$(sha "$NEW")" = "$NEW_SHA" ] || { echo "$NEW is not $NEW_SHA; stop"; exit 1; }
	[ -e /tmp/.X11-unix/X51 ] && { echo ":51 is in use (/tmp/.X11-unix/X51); stop"; exit 1; }
	systemctl --user is-active -q "$UNIT" && { echo "$UNIT runs already; stop"; exit 1; }
	chmod 755 "$NEW"
	systemctl --user reset-failed "$UNIT" 2>/dev/null
	systemd-run --user --unit="$UNIT" --collect -q \
		-E EGL_PLATFORM=wayland -E XWAYLAND_HIDDEN="${HIDDEN:-1}" \
		-E XWAYLAND_APP_ID="${APP:-utdeck.alphaliu01_utdeck}" \
		"$NEW" :51 -geometry 2780x1264 -fullscreen || exit 1
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		[ -e /tmp/.X11-unix/X51 ] && break
		sleep 0.5
	done
	[ -e /tmp/.X11-unix/X51 ] && echo "started: :51, XWAYLAND_HIDDEN=${HIDDEN:-1}, app id ${APP:-utdeck.alphaliu01_utdeck}" ||
		echo "no :51 socket after 5 s"
	journalctl --user -u "$UNIT" -b --no-pager -o cat | tail -8
	;;
stop)
	systemctl --user stop "$UNIT" 2>/dev/null
	systemctl --user reset-failed "$UNIT" 2>/dev/null
	rm -f /tmp/giuliac-rootful/Xwayland
	rmdir /tmp/giuliac-rootful 2>/dev/null
	echo "stopped; :51 socket $([ -e /tmp/.X11-unix/X51 ] && echo "still there" || echo gone)," \
		"test files $([ -e /tmp/giuliac-rootful ] && echo "still there" || echo gone)"
	;;
status)
	pid=$(systemctl --user show -p MainPID --value "$UNIT" 2>/dev/null)
	if [ -z "$pid" ] || [ "$pid" = 0 ]; then
		echo "$UNIT: not running"
	else
		exe=$(sha "/proc/$pid/exe" 2>/dev/null)
		echo "$UNIT: pid $pid, since $(ps -o lstart= -p "$pid"), runs $(echo "$exe" | cut -c1-8)" \
			"$([ "$exe" = "$NEW_SHA" ] && echo "(the test build)" || echo "(not the test build)")"
		echo "  rss $(awk '/^VmRSS/ {print $2 " kB"}' /proc/$pid/status)," \
			"cpu $(awk '{printf "%.2f s", ($14 + $15) / 100}' /proc/$pid/stat)," \
			"kgsl maps $(grep -c kgsl /proc/$pid/maps)"
	fi
	echo "its lines this boot (last 20):"
	journalctl --user -u "$UNIT" -b --no-pager -o short-monotonic 2>/dev/null |
		grep -vE "^-- |Started|Stopped|Deactivated" | tail -20 | sed 's/^/  /'
	echo "Lomiri's lines about apps since the test began (last 8):"
	since=$(systemctl --user show -p ActiveEnterTimestamp --value "$UNIT" 2>/dev/null)
	journalctl --user -u lomiri-full-greeter.service ${since:+--since "$since"} --no-pager -o cat 2>/dev/null |
		grep -iE "not in the Launcher|appid|app id|surface count|xwayland" | tail -8 | sed 's/^/  /'
	printf 'kernel log: GPU page faults %s, GPU hang %s (kernel ring only)\n' \
		"$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')" "$(dmesg 2>/dev/null | grep -c 'GPU hang')"
	;;
*)
	echo "usage: $0 start|stop|status"; exit 1 ;;
esac
