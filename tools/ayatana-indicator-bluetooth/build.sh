#!/bin/sh
# Builds the Bluetooth indicator's service, shipped in the rootfs overlay
# (overlay/system/usr/libexec/ayatana-indicator-bluetooth/ayatana-indicator-bluetooth-service),
# replacing the packaged ayatana-indicator-bluetooth's. See docs/stage4-hardware.md, item 2.
#
#   sh tools/ayatana-indicator-bluetooth/build.sh            the overlay's binary
#   OUT=/some/dir sh tools/ayatana-indicator-bluetooth/build.sh  somewhere else (a live test)
#
# ayatana-indicator-bluetooth at upstream's 26.6.1 tag (the packaged 26.6.1-1ubports1's
# version), plus ayatana-indicator-bluetooth-*.patch (the toggle falls back to BlueZ's Powered when
# /dev/rfkill cannot be opened, which this port's udev rules arrange), cross-built for Ubuntu 24.04
# arm64 in Docker with Ubuntu's hardening flags. The image builds on tools/biometryd's, which this
# script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://github.com/AyatanaIndicators/ayatana-indicator-bluetooth.git
TAG=26.6.1
WORK=${WORK:-$ROOT/out/ayatana-indicator-bluetooth-build}
OUT=${OUT:-$ROOT/overlay/system/usr/libexec/ayatana-indicator-bluetooth}
IMAGE=giuliac-ayatana-bluetooth-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q --branch "$TAG" --depth 1 "$REPO" "$WORK/src"
for p in "$HERE"/ayatana-indicator-bluetooth-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
cp "$ROOT/tools/biometryd/aarch64.cmake" "$WORK/"
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all DEB_HOST_ARCH=arm64
	export CFLAGS="$(dpkg-buildflags --get CFLAGS) $(dpkg-buildflags --get CPPFLAGS)"
	export LDFLAGS="$(dpkg-buildflags --get LDFLAGS)"
	mkdir -p /w/build
	cd /w/build
	cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
		-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBEXECDIR=lib/aarch64-linux-gnu \
		-DCMAKE_INSTALL_LOCALSTATEDIR=/var -DENABLE_TESTS=OFF -DENABLE_COVERAGE=OFF \
		-DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config >/w/cmake.log 2>&1 ||
		{ tail -30 /w/cmake.log; exit 1; }
	make -j"$(nproc)" >/w/make.log 2>&1 || { tail -40 /w/make.log; exit 1; }
	bin=$(find . -name ayatana-indicator-bluetooth-service -type f | head -n 1)
	aarch64-linux-gnu-strip -o /w/ayatana-indicator-bluetooth-service "$bin"
'
mkdir -p "$OUT"
install -m 755 "$WORK/ayatana-indicator-bluetooth-service" "$OUT/ayatana-indicator-bluetooth-service"
sha256sum "$OUT/ayatana-indicator-bluetooth-service"
