#!/bin/sh
# Stage 3, item 17 (docs/stage3-display-performance.md). Run as phablet with the scripts of this
# directory and the patched gltest (gltest-vsync-lock.patch, on UTDeck's tools/ut-probe/gl/gltest.c) in
# /run/user/32011/i17; the phone unlocked. Sets the panel config through the vendor service (not
# saved) and ends on config 0.
# Item 17: a locked run with the display driver's event log on the monotonic clock. Args: config, period, n, offset us
c=$1; per=$2; n=$3; off=$4
D=/run/user/32011/i17; SVC=vendor.qti.hardware.display.config.IDisplayConfig/default; T=/sys/kernel/tracing
cfg() { sudo -n lxc-attach -n android -- /system/bin/service call $SVC 6 i32 1 i32 "$1" >/dev/null; }
clk=$(sed -n 's/.*\[\(.*\)\].*/\1/p' $T/trace_clock)
trap 'cfg 0; sudo -n sh -c "echo 0 > $T/tracing_on; echo > $T/trace; echo $clk > $T/trace_clock"' EXIT INT TERM
export XDG_RUNTIME_DIR=/run/user/32011 WAYLAND_DISPLAY=wayland-0
cfg $c; sleep 1
cd /home/phablet/utdeck-probe/zink
GLTEST_DUMP=$D/swaps.txt GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so \
	timeout 9 $D/gltest wayland 100000 --gles --interval 0 --lock $per $n $((off * 1000)) >$D/gl.log 2>&1 &
sleep 3
sudo -n sh -c "echo mono > $T/trace_clock; echo > $T/trace; echo 1 > $T/tracing_on; sleep 4; echo 0 > $T/tracing_on; grep -v '^#' $T/trace > $D/trace.txt"
wait
echo "trace clock was $clk; $(wc -l < $D/trace.txt) trace lines, $(wc -l < $D/swaps.txt) swaps"
