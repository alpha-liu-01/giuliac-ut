#!/bin/sh
# Builds the Qt 5 platform plugin apps use (ubuntumirclient), shipped in the rootfs overlay
# (overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms/libqpa-ubuntumirclient.so),
# replacing the packaged qtubuntu-android's. See docs/stage3-display-performance.md, item 3.
#
#   sh tools/qtubuntu/build.sh            the overlay's plugin
#   OUT=/some/dir sh tools/qtubuntu/build.sh   somewhere else (a live test)
#
# qtubuntu at the commit the packaged qtubuntu-android 0.66 was built from (b4f0209), plus
# qtubuntu-*.patch (the screen's refresh rate reaches Qt), cross-built for Ubuntu 24.04 arm64
# against the UBports 24.04-2.x libraries in Docker (no root, no qemu), with Debian's cross qmake
# and the same flags as debian/rules (PLATFORM_API_TOUCH). The image builds on tools/biometryd's,
# which this script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/qtubuntu.git
COMMIT=b4f0209c3d7dd59c66755927418a544722850824
WORK=${WORK:-$ROOT/out/qtubuntu-build}
OUT=${OUT:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms}
IMAGE=giuliac-qtubuntu-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/qtubuntu-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	mkdir -p /w/build
	cd /w/build
	aarch64-linux-gnu-qmake "QMAKE_CXXFLAGS=-DPLATFORM_API_TOUCH" /w/src/qtubuntu.pro >/w/qmake.log 2>&1 ||
		{ cat /w/qmake.log; exit 1; }
	make -j"$(nproc)" >/w/make.log 2>&1 || { tail -40 /w/make.log; exit 1; }
	aarch64-linux-gnu-strip -o /w/libqpa-ubuntumirclient.so src/ubuntumirclient/libqpa-ubuntumirclient.so
'
mkdir -p "$OUT"
install -m 644 "$WORK/libqpa-ubuntumirclient.so" "$OUT/libqpa-ubuntumirclient.so"
sha256sum "$OUT/libqpa-ubuntumirclient.so"
