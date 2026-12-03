#!/bin/sh
# Builds two of qtmir's files that Lomiri loads, with this directory's patches, shipped in the rootfs
# overlay and replacing the packaged ones; tools/build-rootfs.sh stops if the root filesystem's
# packaged files are not the build these patches were made for:
# - the QtMir.Application QML plugin (libqtmirapplicationplugin.so, from qml-module-qtmir0.1;
#   overlay/system/usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application/), patches 0001 and 0002:
#   docs/stage3-display-performance.md, item 11 (Lomiri with Wine's windows);
# - qtmir's server library (libqt5mir1server.so.1, from libqt5mir1server1, with qtmir's window
#   management policy; overlay/system/usr/lib/aarch64-linux-gnu/), patch 0003 (added 2026-12-02):
#   UTDeck's port item P13, Lomiri aborting when a window that minimized itself is activated; patch
#   0004 (added 2026-12-02): Lomiri's shell orientation passed on to Mir, for a landscape X screen
#   (UTDeck's "a landscape X screen", P7); patch 0005: the shell's first state for a new window does
#   not undo a fullscreen its client set itself (UTDeck's P14).
#
#   sh tools/qtmir/build.sh               patched, installed into the overlay
#   OUT=/some/dir sh tools/qtmir/build.sh  patched, both files somewhere else (a live test)
#   NOPATCH=1 sh tools/qtmir/build.sh     unpatched, left in $WORK only (to compare with the package)
#   REF=/path/libqt5mir1server.so.1 sh tools/qtmir/build.sh
#                                         also compares the server library's exported symbols,
#                                         needed libraries and soname with REF (the packaged
#                                         library); stops on a difference other than the symbols
#                                         the patches add on purpose (ADDED below; none for
#                                         NOPATCH=1)
#
# qtmir at the commit of the installed package
# (0.7.2+0~20260902145802.6+ubports24.04.2~1.gbp418ba7), cross-built for Ubuntu 24.04 arm64 against
# the UBports 24.04-2.x libraries in Docker (no root, no qemu), with Debian's build flags. From
# stone-ut's tools/qtmir/build.sh (the same patches); a clean build gives the same file as stone's,
# SHA256 9f37c44d4ea6f0fd0d2e4152d6a2b00d1db3d9f369a020f3114769f8ecd66fba.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/qtmir.git
COMMIT=418ba72318961b9a6341c0ee9d81802ef0b61ca3
WORK=${WORK:-$ROOT/out/qtmir-build}
OUT=${OUT:-}
PLUGIN_OUT=${OUT:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application}
LIB_OUT=${OUT:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu}
IMAGE=giuliac-qtmir-cross

rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
if [ -z "${NOPATCH:-}" ]; then
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$HERE"/qtmir-*.patch
fi

docker build -q -t "$IMAGE" "$HERE" >/dev/null
mkdir -p "$WORK/build"
cp "$HERE/aarch64.cmake" "$WORK/"
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all
	eval "$(dpkg-architecture -aarm64 -c dpkg-buildflags --export=sh 2>/dev/null)"
	export CFLAGS="$CFLAGS $CPPFLAGS" CXXFLAGS="$CXXFLAGS $CPPFLAGS"
	cd /w/build
	cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
		-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
		-DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config \
		-DWITH_CONTENTHUB=ON -DWerror=ON -DNO_TESTS=ON >/w/cmake.log
	make -j"$(nproc)" qtmirapplicationplugin qtmirserver >/w/make.log 2>&1 || { tail -40 /w/make.log; exit 1; }
	aarch64-linux-gnu-strip --strip-unneeded -o /w/libqtmirapplicationplugin.so \
		src/modules/QtMir/Application/libqtmirapplicationplugin.so
	lib=$(find . -name "libqt5mir1server.so.1" | head -n 1)
	aarch64-linux-gnu-strip --strip-unneeded -o /w/libqt5mir1server.so.1 "$(readlink -f "$lib")"
'
sha256sum "$WORK/libqtmirapplicationplugin.so" "$WORK/libqt5mir1server.so.1"

# Exported on purpose by qtmir-0004: the Mir object's shellOrientationAngle accessors.
ADDED="_ZNK5qtmir3Mir21shellOrientationAngleEv _ZN5qtmir3Mir24setShellOrientationAngleEi"

if [ -n "${REF:-}" ]; then
	LIB="$WORK/libqt5mir1server.so.1"
	syms() { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
	dyn() { readelf -d "$1" | grep -E 'NEEDED|SONAME' | awk '{print $NF}'; }
	syms "$REF" >"$WORK/ref.syms"
	syms "$LIB" >"$WORK/new.syms"
	if [ -z "${NOPATCH:-}" ]; then
		{ cat "$WORK/ref.syms"; printf '%s\n' $ADDED; } | sort -u >"$WORK/ref.syms.added"
		mv "$WORK/ref.syms.added" "$WORK/ref.syms"
		echo "expecting the reference's symbols plus: $ADDED"
	fi
	dyn "$REF" >"$WORK/ref.dyn"
	dyn "$LIB" >"$WORK/new.dyn"
	echo "exported symbols: $(wc -l <"$WORK/ref.syms") in the reference, $(wc -l <"$WORK/new.syms") in the build"
	if ! diff "$WORK/ref.syms" "$WORK/new.syms" >"$WORK/syms.diff" || ! diff "$WORK/ref.dyn" "$WORK/new.dyn"; then
		head -20 "$WORK/syms.diff"
		echo "the build does not match the reference" >&2
		exit 1
	fi
	echo "symbols, needed libraries and soname match the reference"
fi

if [ -z "${NOPATCH:-}" ]; then
	mkdir -p "$PLUGIN_OUT" "$LIB_OUT"
	install -m 644 "$WORK/libqtmirapplicationplugin.so" "$PLUGIN_OUT/libqtmirapplicationplugin.so"
	install -m 644 "$WORK/libqt5mir1server.so.1" "$LIB_OUT/libqt5mir1server.so.1"
fi
