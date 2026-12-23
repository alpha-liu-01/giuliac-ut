#!/bin/bash
# Builds the graphics addon for Ubuntu Touch 24.04-2.x phones with an Adreno GPU:
#   out/ut-graphics-addon/ut-graphics-addon-<version>.tar.xz, and its SHA-256
# from package/ (the installer, gpu-run, gpu-check, the boot part, the refresh rate), mesa/ (Turnip and Zink), compositor/
# (Ubuntu Touch's display libraries with fixes) and Ubuntu's Vulkan loader.
#
# Usage: [MESA=FOLDER] [COMPOSITOR=FOLDER] bash addons/graphics/build.sh VERSION
#   MESA, COMPOSITOR   finished builds of mesa/build.sh and compositor/build.sh to use, instead of
#                      building them again
set -euo pipefail
VERSION=${1:?usage: build.sh VERSION}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT=$ROOT/out/ut-graphics-addon
CACHE=$OUT/cache
NAME=ut-graphics-addon-$VERSION
D=$OUT/$NAME
umask 022
mkdir -p "$CACHE"
. "$HERE/mesa/mesa.lock"
if [ -z "${MESA:-}" ]; then MESA=$OUT/mesa; "$HERE/mesa/build.sh" "$MESA"; fi
L=$MESA/usr/lib/aarch64-linux-gnu
if [ -z "${COMPOSITOR:-}" ]; then COMPOSITOR=$OUT/comp; "$HERE/compositor/build.sh" "$COMPOSITOR"; fi
(cd "$MESA/usr" && sed -n '/^files:/,$p' ../BUILD-INFO | tail -n +2 | sha256sum -c --quiet)
# A build of other patches than these would be named wrongly by BUILD-INFO
(cd "$HERE/mesa/patches" && sha256sum -- *.patch) | diff - <(sed -n '/^with /,/^files:/p' "$MESA/BUILD-INFO" | sed '1d;$d') ||
	{ echo "$MESA was made from other patches" >&2; exit 1; }

deb=$CACHE/libvulkan1_$LOADER_VERSION.deb
[ -f "$deb" ] || curl -fsSL --retry 3 -o "$deb" "$LOADER_URL"
echo "$LOADER_SHA256  $deb" | sha256sum -c --quiet
[ ! -e "$CACHE/loader" ] || rm -r "$CACHE/loader"
dpkg-deb -x "$deb" "$CACHE/loader"

[ ! -e "$D" ] || rm -r "$OUT/ut-graphics-addon-$VERSION"
mkdir -p "$D"/{bin,units,settings,dbus,compositor/{files,sets},lib/{loader,vulkan,gl},licenses/mesa}
install -m 755 "$HERE/package/install.sh" "$D/"
install -m 755 "$HERE"/package/{gpu-run,gpu-check,compositor,refresh-rate,uninstall} "$D/bin/"
install -m 644 "$HERE"/package/units/* "$D/units/"
install -m 644 "$HERE"/package/settings/* "$D/settings/"
install -m 644 "$HERE"/package/dbus/* "$D/dbus/"
# The sets of each release: a component alone where there is one, and x11. Every file of the release has to
# be in one of them, for exactly that file, and each copy has to be the one its set says
for lock in "$HERE"/compositor/releases/*.lock; do
	sets=("$COMPOSITOR/sets/x11.$(basename "$lock" .lock)")
	while read -r _ c commit _; do [ ! -e "$COMPOSITOR/sets/$c.$commit" ] || sets+=("$COMPOSITOR/sets/$c.$commit"); done < <(grep '^source ' "$lock")
	install -m 644 "${sets[@]}" "$D/compositor/sets/"
	while read -r _ _ stock path; do grep -qh "^$stock [0-9a-f]* $path\$" "${sets[@]}"; done < <(grep '^file ' "$lock")
	while read -r _ new path; do
		[ "$(sha256sum <"$COMPOSITOR/files/$new" | cut -c1-64)" = "$new" ]
		mode=644; case $path in /usr/bin/* | /usr/libexec/*) mode=755 ;; esac
		install -m $mode "$COMPOSITOR/files/$new" "$D/compositor/files/"
	done < <(cat "${sets[@]}")
done
install -m 644 "$HERE/package/README.md" "$D/"
install -m 644 "$HERE/package/LICENSES.md" "$D/licenses/README.md"
install -m 644 "$ROOT/LICENSE" "$D/licenses/MIT"
install -m 644 /usr/share/common-licenses/{GPL-2,GPL-3,LGPL-3} "$D/licenses/"
install -m 644 "$COMPOSITOR/licenses/xwayland.copyright" "$D/licenses/"
cp -R "$CACHE"/mesa/licenses/. "$D/licenses/mesa/"
install -m 644 "$CACHE/mesa/docs/license.rst" "$D/licenses/mesa/"
install -m 644 "$CACHE/loader/usr/share/doc/libvulkan1/copyright" "$D/licenses/libvulkan1.copyright"
echo "$VERSION" >"$D/version"

cp -L "$CACHE/loader/usr/lib/aarch64-linux-gnu/libvulkan.so.1" "$D/lib/loader/"
cp -L "$L/libvulkan_freedreno.so" "$D/lib/vulkan/"
cp -L "$L/libEGL_mesa.so.0" "$L/libGLX_mesa.so.0" "$L"/libgallium-*.so "$D/lib/gl/"
install -m 644 "$MESA/BUILD-INFO" "$D/lib/BUILD-INFO"
# Paths from where the manifests are, so that the folder works from anywhere
api=$(sed -n 's/.*"api_version": *"\([^"]*\)".*/\1/p' "$MESA"/usr/share/vulkan/icd.d/freedreno_icd.*.json)
[ -n "$api" ]
printf '{\n    "file_format_version": "1.0.1",\n    "ICD": {\n        "library_path": "./libvulkan_freedreno.so",\n        "api_version": "%s"\n    }\n}\n' "$api" >"$D/lib/vulkan/icd.json"
printf '{\n    "file_format_version": "1.0.0",\n    "ICD": {\n        "library_path": "%s"\n    }\n}\n' libEGL_mesa.so.0 >"$D/lib/gl/egl_vendor.json"

(cd "$D" && find . -type f ! -name SHA256SUMS | LC_ALL=C sort | tr '\n' '\0' | xargs -0 sha256sum >SHA256SUMS)
STAMP=${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct)}
tar -C "$OUT" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$STAMP" -cf - "$NAME" | xz -T4 --block-size=16MiB -6 >"$OUT/$NAME.tar.xz"
(cd "$OUT" && sha256sum "$NAME.tar.xz" | tee "$NAME.tar.xz.sha256")
echo "$(du -h "$OUT/$NAME.tar.xz" | cut -f1), unpacked $(du -sh "$D" | cut -f1)"
