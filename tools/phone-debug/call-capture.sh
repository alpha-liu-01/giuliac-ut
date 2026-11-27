#!/bin/sh
# Capture one phone call's audio side, for call audio problems (docs/stage4-hardware.md, item 3).
# Run on the phone as phablet (passwordless sudo, development images), before the call:
#   sh call-capture.sh            the audio HAL's logcat lines, and a 10 s recording of the call
#   NOREC=1 sh call-capture.sh    the logcat lines only
# The HAL runs inside PulseAudio, so its lines are those with PulseAudio's pid; logcat's main
# buffer rotates within minutes, which is why it is captured live. The recording: 6 s after the
# card enters the voicecall profile, it is switched to voicecall-record (the HAL's call
# recording, uplink and downlink mixed, 8 kHz mono; a short glitch at each switch), recorded
# for 10 s, and switched back. Results in /home/phablet/call-capture/.
export XDG_RUNTIME_DIR=/run/user/$(id -u)
out=/home/phablet/call-capture
mkdir -p "$out"
pa=$(pgrep -x pulseaudio)
sudo sh -c "lxc-attach -n android -- /system/bin/logcat -b main,system -v threadtime 2>/dev/null |
	grep --line-buffered -E ' $pa ' > $out/hal.log" &
echo "logcat capture for pid $pa started; waiting for a call"
while ! pactl list cards | grep -q "Active Profile: voicecall"; do sleep 0.5; done
echo "call: voicecall profile at $(date +%T)"
sleep 6
if [ -z "$NOREC" ]; then
	pactl set-card-profile droid_card.primary voicecall-record
	sleep 1
	src=$(pactl list sources short | awk '$2 !~ /monitor|fake/ {print $2; exit}')
	echo "recording from: $src"
	[ -n "$src" ] && timeout 10 parecord -d "$src" --raw --format=s16le --rate=8000 \
		--channels=1 "$out/uplink.raw"
	pactl set-card-profile droid_card.primary voicecall
	echo "back to voicecall at $(date +%T); recorded $(stat -c %s "$out/uplink.raw" 2>/dev/null) bytes"
fi
while pactl list cards | grep -q "Active Profile: voicecall"; do sleep 1; done
sleep 2
# [m]ain: the pattern must not match this pkill's own command line
sudo pkill -f "logcat -b [m]ain,system -v threadtime"
sudo chown "$(id -u):$(id -g)" "$out/hal.log"
echo "call over at $(date +%T)"
