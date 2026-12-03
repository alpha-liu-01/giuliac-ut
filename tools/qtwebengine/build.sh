#!/bin/sh
# Builds Qt WebEngine's core library (libQt6WebEngineCore.so.6.10.2, Chromium included) with
# qtwebengine-*.patch (0001: Chromium's frame timer at the screen's refresh rate; 0002: a missing
# include in UBports' hybris camera code, which stops the build here), to replace the packaged
# libqt6webenginecore6's for Qt 6 apps such as Morph. See docs/stage3-display-performance.md,
# items 19 and 20.
#
#   sh tools/qtwebengine/build.sh               out/qtwebengine/libQt6WebEngineCore.so.6.10.2
#   OUT=/some/dir sh tools/qtwebengine/build.sh  somewhere else
#
# The source is the one the installed package was built from: Debian's qt6-webengine
# 6.11.2+dfsg upstream tarball (the same as UBports'), UBports' packaging at bfdd4f6
# (6.11.2+dfsg-3ubports1~ut24.04.2) with its patch series, then our patches. It is cross-built for
# Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries in Docker (no root, no qemu), with
# debian/rules' preparation and configure options, and these differences:
# - no LTO (debian/rules asks for it; a link of this size with it takes hours and much memory, and
#   it changes no interface);
# - no V8 context snapshot (making it runs an arm64 program; V8's startup snapshot is then built
#   into the library instead of read from v8_context_snapshot.bin);
# - the embedded build Qt picks for cross builds turned off, so printing and PDF, WebRTC and
#   extensions are built as in the package (the library's interface must match the packaged Qt
#   WebEngine Quick and Widgets libraries).
# Only the WebEngineCore target is built. The first build compiles all of Chromium (an hour or more
# on many cores); WORK is kept, so a later run with a changed patch rebuilds only what changed
# (KEEP=1). The image builds on tools/biometryd's, which this script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
ORIG=qt6-webengine_6.11.2+dfsg.orig.tar.xz
ORIG_URL=https://deb.debian.org/debian/pool/main/q/qt6-webengine/$ORIG
ORIG_SHA=060cb7baa0416f82610f7ddc3ad32f3cb2e1331298d393eb071bf318bca1252d
PKG_REPO=https://gitlab.com/ubports/development/core/packaging/qt6-webengine.git
PKG_COMMIT=bfdd4f6714cbccd21cb1f7fd8ef9f0ebe13a1cfa
SRC=qtwebengine-everywhere-src-6.11.2
WORK=${WORK:-$ROOT/out/qtwebengine-build}
OUT=${OUT:-$ROOT/out/qtwebengine}
IMAGE=giuliac-qtwebengine-cross
LIB=libQt6WebEngineCore.so.6.10.2

mkdir -p "$WORK"
if [ "${KEEP:-0}" != 1 ] || [ ! -d "$WORK/$SRC" ]; then
	rm -rf "$WORK/$SRC" "$WORK/build" "$WORK/gn-build" "$WORK/pkg"
	[ -f "$WORK/$ORIG" ] || curl -sSfL -o "$WORK/$ORIG" "$ORIG_URL"
	echo "$ORIG_SHA  $WORK/$ORIG" | sha256sum -c --status ||
		{ echo "$ORIG: checksum mismatch" >&2; exit 1; }
	tar -xJf "$WORK/$ORIG" -C "$WORK"
	git clone -q "$PKG_REPO" "$WORK/pkg"
	git -C "$WORK/pkg" checkout -q "$PKG_COMMIT"
	cp -a "$WORK/pkg/debian" "$WORK/$SRC/"
	grep -v -E '^[[:space:]]*(#|$)' "$WORK/$SRC/debian/patches/series" | while read -r p; do
		patch -d "$WORK/$SRC" -p1 --fuzz=0 -s --no-backup-if-mismatch <"$WORK/$SRC/debian/patches/$p"
	done
	for p in "$HERE"/qtwebengine-*.patch; do
		patch -d "$WORK/$SRC" -p1 --fuzz=0 -s --no-backup-if-mismatch <"$p"
	done
fi
cp "$HERE/aarch64.cmake" "$WORK/"
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" -e SRC="$SRC" -e LIB="$LIB" "$IMAGE" sh -c '
	set -e
	cd "/w/$SRC"
	# debian/rules: the system rollup and jQuery, two placeholder files, and the GPU driver
	# workaround list with its Android entries made Linux ones (UBports)
	mkdir -p src/3rdparty/chromium/third_party/node/node_modules/rollup
	cp -a /usr/share/nodejs/rollup/. src/3rdparty/chromium/third_party/node/node_modules/rollup/
	cp /usr/share/javascript/jquery/jquery.min.js examples/webenginewidgets/contentmanipulation/
	cp /usr/share/javascript/jquery/jquery.min.js src/3rdparty/chromium/third_party/pycoverage/coverage/htmlfiles/
	cp /usr/share/javascript/jquery-tablesorter/jquery.tablesorter.min.js \
		src/3rdparty/chromium/third_party/pycoverage/coverage/htmlfiles/
	for f in src/3rdparty/chromium/third_party/devtools-frontend/src/front_end/third_party/lighthouse/lighthouse-dt-bundle.js \
		src/3rdparty/chromium/third_party/devtools-frontend/src/front_end/third_party/lighthouse/report-assets/report-generator.js; do
		mkdir -p "$(dirname "$f")"
		touch "$f"
	done
	B=src/3rdparty/chromium/gpu/config/gpu_driver_bug_list.json
	[ -e "$B.orig" ] || mv "$B" "$B.orig"
	jq ".entries |= map(if .os.type == \"android\" then .os |= { type: \"linux\" } else . end)" "$B.orig" >"$B"
	# gn for this computer, from the same tree, where the cross build looks for it first
	if [ ! -x /w/build/install/bin/gn ]; then
		cmake -S "/w/$SRC/src/gn" -B /w/gn-build -G Ninja -DCMAKE_BUILD_TYPE=Release \
			-DCMAKE_INSTALL_PREFIX=/w/build/install -DCMAKE_C_COMPILER=gcc \
			-DCMAKE_CXX_COMPILER=g++ >/w/gn.log 2>&1 || { tail -30 /w/gn.log; exit 1; }
		ninja -C /w/gn-build install >>/w/gn.log 2>&1 || { tail -30 /w/gn.log; exit 1; }
	fi
	# Debian'"'"'s compiler flags for arm64 (no LTO); Qt uses pkg-config in a cross build only when
	# told where the target'"'"'s .pc files are
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all DEB_HOST_ARCH=arm64
	export CFLAGS="$(dpkg-buildflags --get CFLAGS 2>/dev/null)" CXXFLAGS="$(dpkg-buildflags --get CXXFLAGS 2>/dev/null)" \
		CPPFLAGS="$(dpkg-buildflags --get CPPFLAGS 2>/dev/null)" LDFLAGS="$(dpkg-buildflags --get LDFLAGS 2>/dev/null)"
	export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
	export PKG_CONFIG=/usr/bin/aarch64-linux-gnu-pkg-config PKG_CONFIG_HOST=/usr/bin/pkg-config
	mkdir -p /w/build
	cd /w/build
	if [ ! -f build.ninja ]; then
		cmake "/w/$SRC" -G Ninja -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake \
			-DCMAKE_BUILD_TYPE=None -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
			-DQT_HOST_PATH=/usr -DQT_HOST_PATH_CMAKE_DIR=/usr/lib/x86_64-linux-gnu/cmake \
			-DFEATURE_pkg_config=ON -DCMAKE_LIBRARY_PATH=aarch64-linux-gnu \
			-DFEATURE_webengine_system_ffmpeg=OFF -DFEATURE_webengine_system_icu=ON \
			-DFEATURE_webengine_system_libevent=ON -DFEATURE_webengine_system_libopenjpeg2=ON \
			-DFEATURE_webengine_system_libpng=ON -DFEATURE_webengine_system_libtiff=ON \
			-DFEATURE_webengine_system_libvpx=ON -DFEATURE_webengine_system_openh264=ON \
			-DFEATURE_webengine_system_re2=OFF -DFEATURE_qtpdf_build=ON \
			-DFEATURE_qtpdf_widgets_build=ON -DFEATURE_qtpdf_quick_build=ON \
			-DFEATURE_webengine_proprietary_codecs=ON -DFEATURE_webengine_kerberos=ON \
			-DFEATURE_webengine_embedded_build=OFF >/w/configure.log 2>&1 ||
			{ grep -A6 "CMake Error" /w/configure.log | head -40; exit 1; }
	fi
	ninja WebEngineCore >/w/build.log 2>&1 || { grep -A20 "^FAILED" /w/build.log | head -60; exit 1; }
	aarch64-linux-gnu-strip -o "/w/$LIB" "lib/aarch64-linux-gnu/$LIB"
'
mkdir -p "$OUT"
install -m 644 "$WORK/$LIB" "$OUT/$LIB"
sha256sum "$OUT/$LIB"
