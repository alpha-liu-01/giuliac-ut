#!/bin/sh
# Stage 3, item 17 (docs/stage3-display-performance.md). Run as phablet, the phone unlocked, with
# retire-seq.py in /run/user/32011/i17 and MangoHud layers in mh-base (UTDeck's build) and mh-grid (with
# UTDeck's patch 0004): libMangoHud.so and its layer JSON with library_path pointing there; vkcube-wayland,
# its loader and Turnip from UTDeck's probes in /home/phablet/utdeck-probe.
# Item 17 with UTDeck's limiter: vkcube on Turnip (MAILBOX, as games run), MangoHud hidden with the
# exact cap from RequestCap; variant base (UTDeck's MangoHud) or grid (with patch 0004). Args: variant, cap, secs
v=$1; fps=$2; secs=$3; D=/run/user/32011/i17; P=/home/phablet/utdeck-probe
N=io.github.alphaliu01.utdeck.DisplayTiming1; O=/io/github/alphaliu01/utdeck/DisplayTiming1
set -- $(busctl call $N $O $N RequestCap du "$fps" $$)
cap=$2
printf 'no_display=1\nfps_limit=%s\nfps_limit_method=early\n' "$cap" > $D/mh.conf
export XDG_RUNTIME_DIR=/run/user/32011 WAYLAND_DISPLAY=wayland-0
sleep 1
VK_DRIVER_FILES=$P/turnip-wlegl/turnip_icd.json LD_LIBRARY_PATH=$P/vk VK_ADD_LAYER_PATH=$D/mh-$v \
	VK_LOADER_LAYERS_ENABLE=VK_LAYER_MANGOHUD_overlay_aarch64 MANGOHUD=1 MANGOHUD_CONFIGFILE=$D/mh.conf \
	UTDECK_DISPLAY_TIMING=/run/utdeck/display-timing \
	timeout $((secs + 4)) $P/vk/vkcube-wayland --c 1000000 --present_mode 1 >$D/vkcube.log 2>&1 &
sleep 3
sudo -n python3 -I $D/retire-seq.py "$secs" > $D/seq.txt
wait
awk -v v=$v -v fps="$fps" -v cap="$cap" 'BEGIN { step = 1e3 / cap } { if ($2 < step * 0.9 || $2 > step * 1.1) s++; t++ } END { printf "%s, cap %s (exact %s): %d of %d slipped\n", v, fps, cap, s, t }' $D/seq.txt
