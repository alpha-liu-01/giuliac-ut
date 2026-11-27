#!/bin/sh
# Builds the camera plugin shipped in the rootfs overlay
# (overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/mediaservice/libaalcamera.so), replacing
# the packaged cameraplugin-aal's. See docs/stage4-hardware.md, item 7.
#
#   sh tools/qtubuntu-camera/build.sh
#
# qtubuntu-camera at the commit the packaged cameraplugin-aal 0.5.1 was built from (a167428),
# plus qtubuntu-camera-*.patch (60 fps video), cross-built for Ubuntu 24.04 arm64 against the
# UBports 24.04-2.x libraries in Docker (no root, no qemu), with Debian's cross qmake. The
# image builds on tools/biometryd's, which this script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/qtubuntu-camera.git
COMMIT=a1674289b1da9129231ba100ab4474b59b5c834c
WORK=${WORK:-$ROOT/out/qtubuntu-camera-build}
OUT=$ROOT/overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/mediaservice
IMAGE=giuliac-qtubuntu-camera-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/qtubuntu-camera-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	mkdir -p /w/build
	cd /w/build
	aarch64-linux-gnu-qmake /w/src/aalCamera.pro >/dev/null
	make -j"$(nproc)" sub-src >/dev/null
	aarch64-linux-gnu-strip -o /w/libaalcamera.so src/libaalcamera.so
'
mkdir -p "$OUT"
install -m 644 "$WORK/libaalcamera.so" "$OUT/libaalcamera.so"
sha256sum "$OUT/libaalcamera.so"
