#!/bin/bash
# Makes the test: bash make.sh FOLDER, on the build computer (ffmpeg, a JDK, WAYDROID_TREE with d8 built)
# Each video is a test pattern of 10 frames, in the sizes and codecs phones and messengers use.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:?the folder to make}
T=${WAYDROID_TREE:?set WAYDROID_TREE to the LineageOS 23.2 tree}
mkdir -p "$OUT/videos" "$OUT/classes"
v() { # name.ext size encoder options
	local name=$1 size=$2; shift 2
	ffmpeg -nostdin -v error -y -f lavfi -i "testsrc2=size=$size:rate=10:duration=1" -pix_fmt yuv420p -g 100 "$@" "$OUT/videos/$name" || echo "FAIL $name"
}
for s in 320x240 640x480 854x480 1024x1024 1280x720 1920x1080 1080x1920 3840x2160; do v h264-$s.mp4 $s -c:v libx264 -preset fast & done
for s in 320x240 1280x720 1920x1080 1080x1920 3840x2160; do v hevc-$s.mp4 $s -c:v libx265 -preset fast -x265-params log-level=error -tag:v hvc1 & done
wait
for s in 640x480 1280x720 1920x1080 1080x1920; do v vp9-$s.webm $s -c:v libvpx-vp9 -deadline realtime -cpu-used 5 & done
for s in 640x480 1280x720; do v vp8-$s.webm $s -c:v libvpx -deadline realtime & done
for s in 1280x720 1920x1080; do v av1-$s.mp4 $s -c:v libaom-av1 -cpu-used 8 & done
v mpeg4-640x480.mp4 640x480 -c:v mpeg4 &
v h263-352x288.3gp 352x288 -c:v h263 &
v mpeg2-720x576.ts 720x576 -c:v mpeg2video &
v hevc10-1920x1080.mp4 1920x1080 -c:v libx265 -pix_fmt yuv420p10le -x265-params log-level=error -tag:v hvc1 &
# The visible part starts inside the coded picture
v h264-crop-1200x640.mp4 1280x720 -c:v libx264 -bsf:v h264_metadata=crop_left=32:crop_right=48:crop_top=32:crop_bottom=48 &
wait
# Recorded upright: the picture lies on its side, and the file says so
ffmpeg -nostdin -v error -y -display_rotation 90 -i "$OUT/videos/h264-1920x1080.mp4" -c copy "$OUT/videos/h264-1920x1080-turned.mp4"
javac -Xlint:-options --release 17 -cp "$T/prebuilts/sdk/36/public/android.jar" -d "$OUT/classes" "$HERE/StillTest.java"
java -cp "$T/prebuilts/r8/r8.jar" com.android.tools.r8.D8 --min-api 33 --lib "$T/prebuilts/sdk/36/public/android.jar" --output "$OUT/classes" "$OUT"/classes/*.class
mv "$OUT/classes/classes.dex" "$OUT/still-test.dex"
rm -r "$OUT/classes"
cp "$HERE/still-test.sh" "$OUT/"
