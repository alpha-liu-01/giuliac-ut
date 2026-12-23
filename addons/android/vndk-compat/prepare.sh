#!/bin/sh
# An older vendor's libraries, laid out for waydroid-autoconfig: AOSP's prebuilts
# (platform/prebuilts/vndk/v<N>, Apache-2.0 and others, see NOTICE_FILES), fetched once and checked
# file by file.
#
# Usage: sh addons/android/vndk-compat/prepare.sh VNDK OUT
#   writes OUT/<VNDK>.conf and OUT/<VNDK>/{lib,lib64}/, which belong on the phone in
#   /usr/lib/waydroid-autoconfig/vndk-compat/ or, by hand, /var/lib/waydroid/autoconfig/vndk-compat/
#   CACHE=/a/folder   where the downloads are kept (default: out/vndk-compat-cache)
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
N=${1:?usage: prepare.sh VNDK OUT}
OUT=${2:?usage: prepare.sh VNDK OUT}
[ -f "$HERE/$N/vndk.conf" ] || { echo "no $HERE/$N/vndk.conf" >&2; exit 1; }
. "$HERE/$N/vndk.conf"
C=${CACHE:-$ROOT/out/vndk-compat-cache}/v$VNDK-$COMMIT
URL=https://android.googlesource.com/platform/prebuilts/vndk/v$VNDK/+archive/$COMMIT
fetch() { # path in the repository, folder in the cache
	[ -d "$C/$2" ] && return
	mkdir -p "$C/$2.part"
	curl -fsSL --retry 3 -o "$C/part.tar.gz" "$URL/$1.tar.gz"
	tar -xzf "$C/part.tar.gz" -C "$C/$2.part"
	rm "$C/part.tar.gz"
	mv "$C/$2.part" "$C/$2"
}
for abi in arch-arm-armv8-a arch-arm64-armv8-a; do
	for set in vndk-core vndk-sp; do fetch "arm64/$abi/shared/$set" "$abi/$set"; done
done
fetch common/NOTICE_FILES NOTICE_FILES
# gitiles makes its archives anew each time: only the files in them can be pinned
(cd "$C" && sha256sum -c --quiet "$HERE/$N/files.sha256") ||
	{ echo "VNDK $VNDK: files that do not match $HERE/$N/files.sha256" >&2; exit 1; }

for pair in arch-arm-armv8-a:lib arch-arm64-armv8-a:lib64; do
	mkdir -p "$OUT/$N/${pair#*:}"
	# Only what files.sha256 lists
	sed -n "s|^[0-9a-f]*  \(${pair%:*}/.*\)|\1|p" "$HERE/$N/files.sha256" | while read -r f; do
		install -p -m 644 "$C/$f" "$OUT/$N/${pair#*:}/$(basename "$f")"
	done
done
mkdir -p "$OUT/$N/NOTICE_FILES"
cp -R "$C/NOTICE_FILES/." "$OUT/$N/NOTICE_FILES/"
cat >"$OUT/$N.conf" <<END
# A VNDK $N vendor's libraries (addons/android/vndk-compat), for waydroid-autoconfig.
# lib, lib64: what a vendor's service run in Android gets as its library path
# gpu: also put where Android's vendor GPU driver looks
lib=/vendor/lib/vndk-$N:/vendor_extra/lib
lib64=/vendor/lib64/vndk-$N:/vendor_extra/lib64
gpu=$GPU_LIBS
END
echo "VNDK $N: $(find "$OUT/$N" -name '*.so' | wc -l) libraries, $(du -sh "$OUT/$N" | cut -f1)"
