#!/bin/sh
# Stage 3, item 17 (docs/stage3-display-performance.md). Run as phablet with the scripts of this
# directory and the patched gltest (gltest-vsync-lock.patch, on UTDeck's tools/ut-probe/gl/gltest.c) in
# /run/user/32011/i17; the phone unlocked. Sets the panel config through the vendor service (not
# saved) and ends on config 0.
# Item 17: a vsync-locked limiter, swept over its offset. Args: config, period ns, n, secs, offsets (us)...
c=$1; per=$2; n=$3; secs=$4; shift 4
D=/run/user/32011/i17; SVC=vendor.qti.hardware.display.config.IDisplayConfig/default
cfg() { sudo -n lxc-attach -n android -- /system/bin/service call $SVC 6 i32 1 i32 "$1" >/dev/null; }
trap 'cfg 0' EXIT INT TERM
export XDG_RUNTIME_DIR=/run/user/32011 WAYLAND_DISPLAY=wayland-0
cfg $c; sleep 1
cd /home/phablet/utdeck-probe/zink
lo=$(( per * n * 9 / 10000000 )); hi=$(( per * n * 11 / 10000000 ))
for off in "$@"; do
	GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so \
		timeout $((secs + 3)) $D/gltest wayland 100000 --gles --interval 0 --lock $per $n $((off * 1000)) >$D/gl.log 2>&1 &
	sleep 2
	sudo -n python3 -I $D/retire-seq.py $secs > $D/seq.txt
	wait
	awk -v off=$off -v lo=$lo -v hi=$hi '{ if ($2 < lo || $2 > hi) s++; t++ } END { printf "offset %5d us: %d of %d slipped\n", off, s, t }' $D/seq.txt
done
