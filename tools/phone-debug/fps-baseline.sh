#!/bin/sh
# Stage 3's baseline (docs/stage3-display-performance.md, item 1), with the phone's vibrator as the
# cue for each phase, so the person holding the phone needs no terminal. Run as phablet (ssh), the
# screen on and unlocked on the home screen, unplugged for valid power numbers:
#   sh /home/phablet/fps-baseline.sh
# Phases (fps-panel.py samples each; fps-probe.qml is stone's test app):
#   1 buzz   idle, 10 s: leave the phone alone on the home screen
#   (none)   the test app, 12 s: it opens and closes by itself; leave the phone alone
#   2 buzzes the app drawer, 20 s: open it and scroll it up and down until the next cue
#   3 buzzes System Settings, 20 s: open it and scroll its main list until the next cue
#   1 long   done
# Between cues there are 5 s to get ready. Output: /home/phablet/fps-test/, and a summary at the end.
OUT=/home/phablet/fps-test
cd /home/phablet || exit 1
mkdir -p "$OUT"
rm -f "$OUT"/*.txt
buzz() {   # $1 = count, $2 = length in ms
	i=0
	while [ $i -lt "$1" ]; do
		dbus-send --system --type=method_call --dest=com.lomiri.hfd /com/lomiri/hfd \
			com.lomiri.hfd.Vibrator.vibrate "int32:${2:-150}" >/dev/null 2>&1
		sleep 0.4
		i=$((i + 1))
	done
}
phase() {   # $1 = name, $2 = seconds
	python3 fps-panel.py "$2" > "$OUT/$1.txt"
}

sleep 3
buzz 1
phase 1-idle 10
python3 fps-panel.py 12 > "$OUT/2-probe-panel.txt" &
GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 QT_QPA_PLATFORM=ubuntumirclient \
	MIR_SOCKET=/run/user/32011/mir_socket QT_SELECT=qt5 \
	timeout 13 qmlscene fps-probe.qml > "$OUT/2-probe-app.txt" 2>&1
wait
sleep 2
buzz 2
sleep 5
phase 3-drawer 20
buzz 3
sleep 5
phase 4-settings 20
buzz 1 800

for f in 1-idle 2-probe-panel 3-drawer 4-settings; do
	echo "== $f"
	sed -n '/== summary/,$p' "$OUT/$f.txt" | tail -n +2
done
echo "== 2-probe-app"
grep -E "mean fps" "$OUT/2-probe-app.txt"
