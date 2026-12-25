#!/bin/bash
# Compares the pictures StillTest saved with the first picture of each video: bash compare.sh VIDEOS OUT-FOLDER
# SSIM of the brightness: 1 is the same picture. Also makes OUT-FOLDER/sheet.png, to look at.
set -euo pipefail
V=$1 O=$2
one() {
	png=$1; name=$(basename "$png" .png)
	ffmpeg -nostdin -v error -y -i "$V/$name" -frames:v 1 -update 1 "$O/$name.ref.bmp"
	size=$(ffprobe -v error -show_entries stream=width,height -of csv=p=0:s=x "$png")
	want=$(ffprobe -v error -show_entries stream=width,height -of csv=p=0:s=x "$O/$name.ref.bmp")
	if [ "$size" != "$want" ]; then echo "$name: $size, expected $want"; else
		ssim=$(ffmpeg -nostdin -hide_banner -i "$png" -i "$O/$name.ref.bmp" -lavfi "[0]format=yuv444p[a];[1]format=yuv444p[b];[a][b]ssim" -f null - 2>&1 | grep -o 'Y:[0-9.]*.*' )
		echo "$name: $size SSIM $ssim"
	fi
	ffmpeg -nostdin -v error -y -i "$png" -i "$O/$name.ref.bmp" -lavfi "[0]scale=320:240:force_original_aspect_ratio=decrease,pad=324:244:2:2:gray[a];[1]scale=320:240:force_original_aspect_ratio=decrease,pad=324:244:2:2:gray[b];[a][b]hstack" -frames:v 1 -update 1 "$O/$name.pair.bmp"
}
export -f one; export V O
ls "$O"/*.png | grep -v sheet.png | xargs -P 8 -I{} bash -c 'one {}' | sort
n=$(ls "$O"/*.pair.bmp | wc -l)
ffmpeg -nostdin -v error -y -pattern_type glob -i "$O/*.pair.bmp" -vf "tile=3x$(((n + 2) / 3))" -frames:v 1 -update 1 "$O/sheet.png"
rm "$O"/*.ref.bmp "$O"/*.pair.bmp
