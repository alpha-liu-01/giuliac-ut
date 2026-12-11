#!/bin/sh
# Waydroid OTA channels for the port's images (docs/stage8-waydroid.md, W7): out/waydroid-images/
# (tools/waydroid/build.sh) as the zips and JSON files `waydroid init` and `waydroid upgrade`
# read, so that a phone installs them with
#   sudo waydroid init -c BASE/system -v BASE/vendor
# and needs no local image folder. Waydroid looks for
#   BASE/system/lineage/waydroid_arm64_only/VANILLA.json   (system_channel/rom_type/waydroid_ARCH/
#                                                           system_type)
#   BASE/vendor/waydroid_arm64_only/HALIUM_16.json         (vendor_channel/waydroid_ARCH/vendor_type)
# each {"response": [{"datetime", "filename", "id" (the zip's SHA-256), "romtype", "size", "url",
# "version"}]}; it downloads the zip at "url", checks "id", and unpacks it into its image folder
# (/usr/lib/waydroid/tools/helpers/images.py). A newer "datetime" is an update.
# ARCH is what Waydroid detects on the phone: arm64_only, as its Oryon cores run no 32-bit code
# (helpers/arch.py, is_32bit_capable), the same as the images (build.sh's waydroid_arm64_only).
#
# Usage: sh tools/waydroid/make-ota.sh BASE_URL [ZIP_URL_BASE]
#   BASE_URL      where the two JSON trees will be served (no trailing slash)
#   ZIP_URL_BASE  where the zips will be served (default: BASE_URL/zips), for example a release's
#                 download folder
# Writes out/waydroid-ota/{system,vendor,zips}/; nothing is sent anywhere.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BASE=${1:?usage: make-ota.sh BASE_URL [ZIP_URL_BASE]}
ZIPBASE=${2:-$BASE/zips}
IMG=$ROOT/out/waydroid-images
OUT=$ROOT/out/waydroid-ota
for f in system.img vendor.img; do
	[ -f "$IMG/$f" ] || { echo "no $IMG/$f: run tools/waydroid/build.sh build" >&2; exit 1; }
done
(cd "$IMG" && sha256sum -c --quiet SHA256SUMS) || { echo "$IMG does not match its SHA256SUMS" >&2; exit 1; }

# The images' own build time (their modification time), so that a rebuild is an update
stamp=$(stat -c %Y "$IMG/system.img")
version=$(date -u -d "@$stamp" +%Y%m%d)
ARCH=arm64_only
mkdir -p "$OUT/zips" "$OUT/system/lineage/waydroid_$ARCH" "$OUT/vendor/waydroid_$ARCH"

entry() {   # name image json romtype
	zip=lineage-23.2-$version-giuliac-$1.zip
	rm -f "$OUT/zips/$zip"
	# no folder in the zip: Waydroid unpacks it straight into its image folder
	(cd "$IMG" && zip -q -1 -X "$OUT/zips/$zip" "$2")
	sum=$(sha256sum "$OUT/zips/$zip" | cut -d' ' -f1)
	size=$(stat -c %s "$OUT/zips/$zip")
	cat > "$3" <<EOF
{
  "response": [
    {
      "datetime": $stamp,
      "filename": "$zip",
      "id": "$sum",
      "romtype": "$4",
      "size": $size,
      "url": "$ZIPBASE/$zip",
      "version": "$version"
    }
  ]
}
EOF
	echo "$zip $size bytes, SHA-256 $sum"
}
entry system system.img "$OUT/system/lineage/waydroid_$ARCH/VANILLA.json" VANILLA
entry vendor vendor.img "$OUT/vendor/waydroid_$ARCH/HALIUM_16.json" HALIUM_16
echo "channels: $BASE/system and $BASE/vendor (files in $OUT)"
