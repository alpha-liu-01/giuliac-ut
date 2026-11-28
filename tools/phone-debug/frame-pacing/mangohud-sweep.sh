#!/bin/sh
# Stage 3, item 17 (docs/stage3-display-performance.md). Run as phablet, the phone unlocked, with
# retire-seq.py in /run/user/32011/i17 and MangoHud layers in mh-base (UTDeck's build) and mh-grid (with
# UTDeck's patch 0004): libMangoHud.so and its layer JSON with library_path pointing there; vkcube-wayland,
# its loader and Turnip from UTDeck's probes in /home/phablet/utdeck-probe.
# Item 17: vkcube with MangoHud (patch 0004) at 90 Hz, cap 45, swept over the offset by its own timing
# file (a fresh vsync each second). Args: secs, offsets (us)...
secs=$1; shift; D=/run/user/32011/i17; P=/home/phablet/utdeck-probe
N=io.github.alphaliu01.utdeck.DisplayTiming1; O=/io/github/alphaliu01/utdeck/DisplayTiming1
set -- $(busctl call $N $O $N RequestCap du 45 $$) "$@"; cap=$2; per=$4; shift 5
printf 'no_display=1\nfps_limit=%s\nfps_limit_method=early\n' "$cap" > $D/mh.conf
export XDG_RUNTIME_DIR=/run/user/32011 WAYLAND_DISPLAY=wayland-0
for off in "$@"; do
	( while :; do v=$(sed -n 's/^VSYNC=//p' /sys/class/drm/sde-crtc-0/vsync_event)
	  printf 'period_ns=%s\nvsync_ns=%s\noffset_ns=%s\n' $per $v $((off * 1000)) > $D/t.tmp; mv $D/t.tmp $D/timing; sleep 1; done ) &
	W=$!; sleep 1
	VK_DRIVER_FILES=$P/turnip-wlegl/turnip_icd.json LD_LIBRARY_PATH=$P/vk VK_ADD_LAYER_PATH=$D/mh-grid \
		VK_LOADER_LAYERS_ENABLE=VK_LAYER_MANGOHUD_overlay_aarch64 MANGOHUD=1 MANGOHUD_CONFIGFILE=$D/mh.conf \
		UTDECK_DISPLAY_TIMING=$D/timing timeout $((secs + 4)) $P/vk/vkcube-wayland --c 1000000 --present_mode 1 >$D/vkcube.log 2>&1 &
	C=$!; sleep 3
	sudo -n python3 -I $D/retire-seq.py "$secs" > $D/seq.txt
	wait $C; kill $W
	awk -v off=$off -v cap="$cap" 'BEGIN { step = 1e3 / cap } { if ($2 < step * 0.9 || $2 > step * 1.1) s++; t++ } END { printf "offset %5d us: %d of %d slipped\n", off, s, t }' $D/seq.txt
done
