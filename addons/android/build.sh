#!/bin/bash
# Builds the Android apps addon for Ubuntu Touch 24.04-2.x phones:
#   out/ut-android-addon/ut-android-addon-<version>.tar.xz, and its SHA-256
# from package/ (the installer, units), autoconfig/, vibration/, vndk-compat/, this port's shared folder and
# location bridge, and UBports' Waydroid packages with patches/waydroid/ (package/waydroid.lock).
# No Android image is in it: tools/waydroid/build.sh. The same files give the same archive.
#
# Usage: bash addons/android/build.sh VERSION
set -euo pipefail
VERSION=${1:?usage: build.sh VERSION}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT=$ROOT/out/ut-android-addon
CACHE=$OUT/cache
NAME=ut-android-addon-$VERSION
D=$OUT/$NAME
POOL=http://repo.ubports.com/pool/main/w/waydroid
umask 022
mkdir -p "$CACHE"
[ -e "$D" ] && rm -r "$OUT/ut-android-addon-$VERSION"
mkdir -p "$D"/{bin,tools,units,user-units,licenses}

install -m 755 "$HERE/package/install.sh" "$D/install.sh"
install -m 755 "$HERE/package/addon" "$HERE/autoconfig/waydroid-autoconfig" \
	"$HERE/vibration/waydroid-vibrator-bridge.py" \
	"$ROOT"/overlay/system/usr/libexec/giuliac/{waydroid-share,waydroid-gnss-bridge.py} "$D/bin/"
install -m 644 "$HERE"/package/units/* "$D/units/"
install -m 644 "$HERE"/package/user-units/* "$D/user-units/"
install -m 644 "$HERE/package/README.md" "$D/README.md"
install -m 644 "$ROOT/LICENSE" "$D/licenses/MIT"
install -m 644 /usr/share/common-licenses/GPL-3 "$D/licenses/GPL-3"
install -m 644 "$HERE/package/LICENSES.md" "$D/licenses/README.md"
echo "$VERSION" >"$D/version"
install -m 644 "$HERE/package/images-address" "$D/images-address"

# Waydroid's tools/ folder of each known version, patched; no fuzz. Named by the sum of the one it
# replaces (the same command as in package/addon and package/install.sh)
sum_of() { (cd "$1" && find . -type f ! -path '*/__pycache__/*' | LC_ALL=C sort | tr '\n' '\0' | xargs -0 sha256sum | sha256sum | cut -c1-64); }
grep -v '^#' "$HERE/package/waydroid.lock" | while read -r version sha; do
	deb=$CACHE/waydroid_$version.deb
	[ -f "$deb" ] || curl -fsSL --retry 3 -o "$deb" "$POOL/waydroid_${version}_all.deb"
	echo "$sha  $deb" | sha256sum -c --quiet
	w=$(mktemp -d "$OUT/tmp.XXXXXX")
	dpkg-deb -x "$deb" "$w"
	stock=$(sum_of "$w/usr/lib/waydroid/tools")
	for p in "$ROOT"/patches/waydroid/*.patch; do patch -d "$w" --fuzz=0 --no-backup-if-mismatch -s -p1 <"$p"; done
	python3 -I -B -c 'import ast, pathlib, sys
for f in pathlib.Path(sys.argv[1]).rglob("*.py"): ast.parse(f.read_text(), str(f))' "$w/usr/lib/waydroid/tools"
	cp -R "$w/usr/lib/waydroid/tools" "$D/tools/$stock"
	sum_of "$D/tools/$stock" >"$D/tools/$stock.sum"
	echo "$version" >"$D/tools/$stock.version"
	install -m 644 "$w/usr/lib/systemd/user/waydroid-session.service" "$D/user-units/"
	case $w in "$OUT"/tmp.??????) rm -r "$w" ;; esac
	echo "Waydroid $version: patched"
done

for conf in "$HERE"/vndk-compat/*/vndk.conf; do
	CACHE=$CACHE/vndk sh "$HERE/vndk-compat/prepare.sh" "$(basename "$(dirname "$conf")")" "$D/vndk-compat"
done

find "$D" -name __pycache__ -o -name '*.orig' -o -name '*.rej' | grep . && { echo "files that do not belong there" >&2; exit 1; }
(cd "$D" && find . -type f ! -name SHA256SUMS | LC_ALL=C sort | tr '\n' '\0' | xargs -0 sha256sum >SHA256SUMS)
# Last change of the sources, so that the archive depends on nothing else
STAMP=${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct)}
tar -C "$OUT" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$STAMP" -cf - "$NAME" | xz -T4 --block-size=16MiB -6 >"$OUT/$NAME.tar.xz"
(cd "$OUT" && sha256sum "$NAME.tar.xz" | tee "$NAME.tar.xz.sha256")
echo "$(du -h "$OUT/$NAME.tar.xz" | cut -f1), unpacked $(du -sh "$D" | cut -f1)"
