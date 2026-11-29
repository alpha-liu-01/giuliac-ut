#!/bin/sh
# Builds PulseAudio's droid source library (libdroid-source-30.so, the source half of
# module-droid-card-30), shipped in the rootfs overlay
# (overlay/system/usr/lib/pulse-16.1+dfsg1/modules/libdroid-source-30.so), replacing the packaged
# pulseaudio-modules-droid-30's. See docs/stage4-hardware.md, item 17 (UTDeck's port item P10:
# playback broke up while the same program recorded).
#
#   sh tools/pulseaudio-modules-droid/build.sh               the overlay's library
#   OUT=/some/dir sh tools/pulseaudio-modules-droid/build.sh  somewhere else (a live test)
#
# The packaged 14.2.109-0ubports2 (UBports' packaging at 4ad1b20): mer-hybris's tag 14.2.109 with
# UBports' debian/patches, plus pulseaudio-modules-droid-*.patch, cross-built for Ubuntu 24.04 arm64
# against the UBports 24.04-2.x PulseAudio 16.1 headers in Docker (no root, no qemu), with the
# package's own meson options. Only the source library is taken: the patch changes nothing else,
# and it keeps the interface of the packaged libdroid-util-30.so it links to.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
UPSTREAM=https://github.com/mer-hybris/pulseaudio-modules-droid.git
TAG=14.2.109
PACKAGING=https://gitlab.com/ubports/development/core/packaging/pulseaudio-modules-droid.git
PACKAGING_COMMIT=4ad1b20
PULSE_VERSION=16.1+dfsg1
WORK=${WORK:-$ROOT/out/pulseaudio-modules-droid-build}
OUT=${OUT:-$ROOT/overlay/system/usr/lib/pulse-$PULSE_VERSION/modules}
IMAGE=giuliac-padroid-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git -c advice.detachedHead=false clone -q --depth 1 --branch "$TAG" "$UPSTREAM" "$WORK/src"
git clone -q "$PACKAGING" "$WORK/packaging"
git -C "$WORK/packaging" checkout -q "$PACKAGING_COMMIT"
grep -v '^#' "$WORK/packaging/debian/patches/series" | while read -r p; do
	[ -n "$p" ] && patch -s -p1 -d "$WORK/src" < "$WORK/packaging/debian/patches/$p"
done
for p in "$HERE"/pulseaudio-modules-droid-*.patch; do
	patch -s -p1 -d "$WORK/src" < "$p"
done
echo "$TAG" > "$WORK/src/.tarball-version"
cat > "$WORK/cross.txt" <<'EOF'
[binaries]
c = 'aarch64-linux-gnu-gcc'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'aarch64-linux-gnu-pkg-config'

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
EOF
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" -e PULSE_VERSION="$PULSE_VERSION" "$IMAGE" sh -c '
	set -e
	meson setup /w/build /w/src --cross-file /w/cross.txt --prefix=/usr --libdir=lib/aarch64-linux-gnu \
		--buildtype=plain -Dc_args="-O2 -g" \
		-Dmodlibexecdir=lib/pulse-$PULSE_VERSION/modules -Dandroid-headers=android-headers-30 \
		-Dmodule-suffix=30 > /w/meson.log 2>&1 || { tail -30 /w/meson.log; exit 1; }
	ninja -C /w/build > /w/ninja.log 2>&1 || { tail -40 /w/ninja.log; exit 1; }
	DESTDIR=/w/install meson install -C /w/build --no-rebuild > /w/install.log 2>&1   # sets the real RUNPATH
	aarch64-linux-gnu-strip -o /w/libdroid-source-30.so /w/install/usr/lib/pulse-$PULSE_VERSION/modules/libdroid-source-30.so
'
mkdir -p "$OUT"
install -m 644 "$WORK/libdroid-source-30.so" "$OUT/libdroid-source-30.so"
sha256sum "$OUT/libdroid-source-30.so"
