#!/bin/sh
# Builds Mir's Android platform module (graphics-android2.so.16, mir-android2-platform's server
# platform), shipped in the rootfs overlay
# (overlay/system/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16),
# replacing the packaged mir1-platform-graphics-android2-16's. See
# docs/stage3-display-performance.md, item 3.
#
#   sh tools/mir-android2-platform/build.sh              the overlay's module
#   OUT=/some/dir sh tools/mir-android2-platform/build.sh  somewhere else (a live test)
#
# mir-android2-platform at the commit the packaged 1.8.0~20260320103600.20~72f96d2 was built from
# (72f96d2), plus mir-android2-platform-*.patch (the display configuration read again when the
# refresh rate changes; one EGLImage per buffer and display, so screen capture sessions no longer
# leak GPU memory, docs/utcapture-port-items.md, item C1), cross-built for Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries
# in Docker (no root, no qemu), as stone-ut's tools/upstream/build-mir-android2-platform.sh.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/hybris-support/mir-android2-platform.git
COMMIT=72f96d2
WORK=${WORK:-$ROOT/out/mir-android2-platform-build}
OUT=${OUT:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu/mir1/server-platform}
IMAGE=giuliac-mir-android2-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/mir-android2-platform-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker build -q -t "$IMAGE" "$HERE" >/dev/null
mkdir -p "$WORK/build"
cp "$ROOT/tools/biometryd/aarch64.cmake" "$WORK/"
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	cd /w/build
	cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo \
		-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
		-DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config -DMIR_ENABLE_TESTS=OFF >/w/cmake.log
	make -j"$(nproc)" mirplatformgraphicsandroid >/w/make.log 2>&1 || { tail -40 /w/make.log; exit 1; }
	so=$(find . -name "graphics-android2.so.*" -type f | head -n 1)
	aarch64-linux-gnu-strip -o /w/graphics-android2.so.16 "$so"
'
mkdir -p "$OUT"
install -m 644 "$WORK/graphics-android2.so.16" "$OUT/graphics-android2.so.16"
sha256sum "$OUT/graphics-android2.so.16"
