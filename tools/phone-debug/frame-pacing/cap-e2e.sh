#!/bin/sh
# Stage 3, item 17 (docs/stage3-display-performance.md). Run as phablet, the phone unlocked, with
# retire-seq.py and the patched gltest (gltest-vsync-lock.patch) in /run/user/32011/i17.
# Item 17: the whole chain as a game would use it. RequestCap (held by this script), then gltest with
# the exact cap, its deadlines snapped to the timing file; slips over N seconds. Args: cap, secs
fps=$1; secs=$2; D=/run/user/32011/i17
N=io.github.alphaliu01.utdeck.DisplayTiming1; O=/io/github/alphaliu01/utdeck/DisplayTiming1
set -- $(busctl call $N $O $N RequestCap du "$fps" $$)
cap=$2; period=$4
export XDG_RUNTIME_DIR=/run/user/32011 WAYLAND_DISPLAY=wayland-0
sleep 1
cd /home/phablet/utdeck-probe/zink
GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so \
	timeout $((secs + 3)) $D/gltest wayland 100000 --gles --interval 0 --limit "$cap" --timing /run/utdeck/display-timing >$D/gl.log 2>&1 &
sleep 2
sudo -n python3 -I $D/retire-seq.py "$secs" > $D/seq.txt
wait
awk -v fps="$fps" -v cap="$cap" -v p="$period" 'BEGIN { step = 1e3 / cap } { if ($2 < step * 0.9 || $2 > step * 1.1) s++; t++ } END { printf "cap %s (exact %s, period %d ns): %d of %d slipped\n", fps, cap, p, s, t }' $D/seq.txt
