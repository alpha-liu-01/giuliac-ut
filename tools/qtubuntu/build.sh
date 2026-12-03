#!/bin/sh
# Builds the Qt 5 and Qt 6 platform plugins apps use (ubuntumirclient), shipped in the rootfs
# overlay, replacing the packaged qtubuntu-android's and qtubuntu-qt6's:
#   overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms/libqpa-ubuntumirclient.so
#   overlay/system/usr/lib/aarch64-linux-gnu/qt6/plugins/platforms/libqpa-ubuntumirclient.so
# See docs/stage3-display-performance.md, item 3, and items 19 and 20 for the Qt 6 one.
#
#   sh tools/qtubuntu/build.sh                          the overlay's plugins
#   OUT=/some/dir OUT6=/other/dir sh tools/qtubuntu/build.sh   somewhere else (a live test)
#
# qtubuntu at the commit the packaged qtubuntu-android and qtubuntu-qt6 0.66 were built from
# (b4f0209, one source package, qtubuntu-gles), plus qtubuntu-*.patch (the screen's refresh rate
# reaches Qt), cross-built for Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries in
# Docker (no root, no qemu), as debian/rules builds them: the Qt 5 plugin with Debian's cross
# qmake, the Qt 6 one with CMake and Debian's compiler flags, both with PLATFORM_API_TOUCH. The
# image builds on tools/biometryd's, which this script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/qtubuntu.git
COMMIT=b4f0209c3d7dd59c66755927418a544722850824
WORK=${WORK:-$ROOT/out/qtubuntu-build}
OUT=${OUT:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms}
OUT6=${OUT6:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu/qt6/plugins/platforms}
IMAGE=giuliac-qtubuntu-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/qtubuntu-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
cp "$ROOT/tools/biometryd/aarch64.cmake" "$WORK/"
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
	# Qt 6: the host Qt (QT_HOST_PATH) gives the tools, the arm64 Qt the libraries; the flags
	# taken in the source tree, as dpkg-buildpackage does (source paths recorded as ".")
	cd /w/src
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all DEB_HOST_ARCH=arm64
	export CFLAGS="$(dpkg-buildflags --get CFLAGS 2>/dev/null)" CXXFLAGS="$(dpkg-buildflags --get CXXFLAGS 2>/dev/null)" \
		CPPFLAGS="$(dpkg-buildflags --get CPPFLAGS 2>/dev/null)" LDFLAGS="$(dpkg-buildflags --get LDFLAGS 2>/dev/null)"
	mkdir -p /w/build-qt6
	cd /w/build-qt6
	cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
		-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
		-DQT_HOST_PATH=/usr -DQT_HOST_PATH_CMAKE_DIR=/usr/lib/x86_64-linux-gnu/cmake \
		-DPLATFORM_API_TOUCH=ON >/w/cmake-qt6.log 2>&1 || { tail -40 /w/cmake-qt6.log; exit 1; }
	make -j"$(nproc)" >/w/make-qt6.log 2>&1 || { tail -40 /w/make-qt6.log; exit 1; }
	aarch64-linux-gnu-strip -o /w/libqpa-ubuntumirclient-qt6.so \
		"$(find . -name libqpa-ubuntumirclient.so -type f | head -n1)"
'
mkdir -p "$OUT" "$OUT6"
install -m 644 "$WORK/libqpa-ubuntumirclient.so" "$OUT/libqpa-ubuntumirclient.so"
install -m 644 "$WORK/libqpa-ubuntumirclient-qt6.so" "$OUT6/libqpa-ubuntumirclient.so"
sha256sum "$OUT/libqpa-ubuntumirclient.so" "$OUT6/libqpa-ubuntumirclient.so"
