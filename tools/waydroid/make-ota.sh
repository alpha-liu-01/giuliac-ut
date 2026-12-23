#!/bin/sh
# Waydroid OTA channels for the Android images (docs/stage8-waydroid.md, W7; docs/stage9-addons.md):
# out/waydroid-images/ and out/waydroid-images-waydroid_arm64/ (tools/waydroid/build.sh) as the zips
# and JSON files `waydroid init` and `waydroid upgrade` read, so that a phone installs them with
#   sudo waydroid init -c BASE/system -v BASE/vendor
# and needs no local image folder. Waydroid looks for
#   BASE/system/lineage/waydroid_ARCH/VANILLA.json   (system_channel/rom_type/waydroid_ARCH/system_type)
#   BASE/vendor/waydroid_ARCH/HALIUM_16.json         (vendor_channel/waydroid_ARCH/vendor_type)
# each {"response": [{"datetime", "filename", "id" (the zip's SHA-256), "romtype", "size", "url",
# "version"}]}; it downloads the zip at "url", checks "id", and unpacks it into its image folder
# (/usr/lib/waydroid/tools/helpers/images.py). A newer "datetime" is an update.
# ARCH is what Waydroid detects on the phone (helpers/arch.py): arm64_only for processors that run no
# 32-bit code, such as the Ace 5's, else arm64. The vendor type is the Android version of the phone's
# vendor partition. One vendor image serves them all, and is offered to those it can work with:
# HALIUM_12 to HALIUM_13 are missing until addons/android/vndk-compat/ has their libraries, so that
# `waydroid init` says so instead of installing an Android that does not start.
#
# Usage: [ARCHS="arm64_only arm64"] [OUT=FOLDER] sh tools/waydroid/make-ota.sh BASE_URL [ZIP_URL_BASE]
#   BASE_URL      where the two JSON trees will be served (no trailing slash)
#   ZIP_URL_BASE  where the zips will be served (default: BASE_URL/zips), for example a release's
#                 download folder
# Writes out/waydroid-ota/{system,vendor,zips}/; nothing is sent anywhere.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BASE=${1:?usage: make-ota.sh BASE_URL [ZIP_URL_BASE]}
ZIPBASE=${2:-$BASE/zips}
OUT=${OUT:-$ROOT/out/waydroid-ota}
VENDOR_TYPES="HALIUM_11 HALIUM_14 HALIUM_15 HALIUM_16"

entry() { # name image romtype: the zip, and its JSON to standard output
	zip=lineage-23.2-$version-$arch-$1.zip
	rm -f "$OUT/zips/$zip"
	# no folder in the zip: Waydroid unpacks it straight into its image folder
	(cd "$img" && zip -q -1 -X "$OUT/zips/$zip" "$2")
	sum=$(sha256sum "$OUT/zips/$zip" | cut -d' ' -f1)
	size=$(stat -c %s "$OUT/zips/$zip")
	cat <<EOF
{
  "response": [
    {
      "datetime": $stamp,
      "filename": "$zip",
      "id": "$sum",
      "romtype": "$3",
      "size": $size,
      "url": "$ZIPBASE/$zip",
      "version": "$version"
    }
  ]
}
EOF
	echo "$zip $size bytes, SHA-256 $sum" >&2
}

channel() { # arch
	arch=$1
	img=$ROOT/out/waydroid-images
	[ "$arch" = arm64_only ] || img=$img-waydroid_$arch
	for f in system.img vendor.img SHA256SUMS; do
		[ -f "$img/$f" ] || { echo "no $img/$f: run tools/waydroid/build.sh build" >&2; return 1; }
	done
	(cd "$img" && sha256sum -c --quiet SHA256SUMS) || { echo "$img does not match its SHA256SUMS" >&2; return 1; }
	# The images' own build time (their modification time), so that a rebuild is an update
	stamp=$(stat -c %Y "$img/system.img")
	version=$(date -u -d "@$stamp" +%Y%m%d)
	mkdir -p "$OUT/zips" "$OUT/system/lineage/waydroid_$arch" "$OUT/vendor/waydroid_$arch"
	entry system system.img VANILLA >"$OUT/system/lineage/waydroid_$arch/VANILLA.json"
	for type in $VENDOR_TYPES; do
		json=$OUT/vendor/waydroid_$arch/$type.json
		if [ "$type" = "${VENDOR_TYPES%% *}" ]; then first=$json; entry vendor vendor.img HALIUM >"$json"
		else cp "$first" "$json"; fi
	done
}

# Side by side: most of the time is one core packing one image
pids=
for a in ${ARCHS:-arm64_only arm64}; do channel "$a" & pids="$pids $!"; done
bad=0
for pid in $pids; do wait "$pid" || bad=1; done
[ $bad = 0 ] || exit 1
echo "channels: $BASE/system and $BASE/vendor (files in $OUT)"
