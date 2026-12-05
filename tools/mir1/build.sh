#!/bin/sh
# Builds Mir 1.8.3's server library (libmir1server.so.53, from libmir1server53, the display server
# inside Lomiri) with this directory's patches, shipped in the rootfs overlay
# (overlay/system/usr/lib/aarch64-linux-gnu/libmir1server.so.53), replacing the packaged one.
# tools/build-rootfs.sh stops if the root filesystem's packaged library is not the build these
# patches were made for. See docs/stage3-display-performance.md, item 11 (Mir's warning on every
# subsurface frame; UTDeck's port item P12; mir1-0001), and items 19 and 20 (opaque X11 windows
# drawn without blending, so Xwayland can flip them; UTDeck's graphics paths, optimization C;
# mir1-0002; and a landscape X screen while Lomiri shows landscape, with screen-sized X11 windows
# made fullscreen; UTDeck's P7 follow-up; mir1-0003; the state an X11 client asks for while its
# window is mapped kept; UTDeck's P14; mir1-0004; a fullscreen X11 window kept at the size of its
# client's emulated mode, a game's lower resolution; UTDeck's P15; mir1-0005). Also a screen capture
# session's GL context released after each capture, so the system compositor frees the session's GPU
# memory when it ends (docs/utcapture-port-items.md, item C1; UTCapture; mir1-0006).
#
#   sh tools/mir1/build.sh                          patched, installed into the overlay
#   OUT=/some/dir sh tools/mir1/build.sh            patched, somewhere else (a live test)
#   NOPATCH=1 sh tools/mir1/build.sh                unpatched, left in $WORK only
#   REF=/path/libmir1server.so.53 sh tools/mir1/build.sh
#                                                   also compares the build's exported symbols,
#                                                   needed libraries and soname with REF (the
#                                                   packaged library); stops on a difference other
#                                                   than the symbols the patches add on purpose
#                                                   (ADDED below; none for NOPATCH=1)
#
# The source is what the installed package (1.8.3-0ubports1+0~20260922183534.3+ubports24.04.2~1
# .gbp5e637d) was built from: upstream's v1.8.3 tarball (UBports' +dfsg repack only drops CI and
# test files) with UBports' packaging/mir1 at 5e637dbb applied (debian/patches/series), cross-built
# for Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries in Docker (no root, no qemu), with
# Debian's build flags and debian/rules' configure options. Only the mir1server target is built.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
PKG_REPO=https://gitlab.com/ubports/development/core/packaging/mir1.git
PKG_COMMIT=5e637dbb3b8c55e2040e75d4743a2e6172be4d68
TARBALL=https://github.com/canonical/mir/archive/refs/tags/v1.8.3.tar.gz
TARBALL_SHA=47409843564623389bd3c84fbd9f919d07b62c3f06844d3abaef83b20e661ba1
WORK=${WORK:-$ROOT/out/mir1-build}
OUT=${OUT:-$ROOT/overlay/system/usr/lib/aarch64-linux-gnu}
IMAGE=giuliac-mir1-cross

rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$PKG_REPO" "$WORK/pkg"
git -C "$WORK/pkg" checkout -q "$PKG_COMMIT"
curl -sfL -o "$WORK/mir-1.8.3.tar.gz" "$TARBALL"
echo "$TARBALL_SHA  $WORK/mir-1.8.3.tar.gz" | sha256sum -c --quiet
tar -xzf "$WORK/mir-1.8.3.tar.gz" -C "$WORK"
mv "$WORK/mir-1.8.3" "$WORK/src"

# The package's patches, in debian/patches/series order.
grep -v -e '^#' -e '^[[:space:]]*$' "$WORK/pkg/debian/patches/series" | while read -r p; do
	patch -s -p1 -d "$WORK/src" --fuzz=0 <"$WORK/pkg/debian/patches/$p"
done
if [ -z "${NOPATCH:-}" ]; then
	for p in "$HERE"/mir1-*.patch; do
		patch -s -p1 -d "$WORK/src" --fuzz=0 <"$p"
	done
fi

# The build runs the Wayland wrapper generator it has just built; for arm64 that cannot run here,
# so UBports' amd64 build of the same version (in the image) is used. Only the build changes.
GEN="$WORK/src/src/wayland/generated/CMakeLists.txt"
grep -q '${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator' "$GEN"
sed -i -e 's|${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator|/usr/bin/mir1_wayland_generator|g' \
	-e '/^[[:space:]]*DEPENDS mir1_wayland_generator[[:space:]]*$/d' "$GEN"
if grep -n -e '${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator' -e 'DEPENDS.*mir1_wayland_generator' "$GEN"; then
	echo "$GEN still runs or depends on the built generator" >&2
	exit 1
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
		-DCMAKE_INSTALL_LIBEXECDIR=lib/aarch64-linux-gnu/mir \
		-DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config \
		-DMIR_BUILD_INTERPROCESS_TESTS=OFF -DMIR_FATAL_COMPILE_WARNINGS=OFF \
		-DMIR_ENABLE_WLCS_TESTS=OFF -DMIR_EGL_SUPPORTED=ON -DMIR_LINK_TIME_OPTIMIZATION=ON \
		-DMIR_USE_LD=ld -DMIR_ENABLE_TESTS=OFF "-DMIR_PLATFORM=mesa-kms;mesa-x11;wayland" \
		>/w/cmake.log 2>&1 || { tail -40 /w/cmake.log; exit 1; }
	make -j"$(nproc)" mir1server >/w/make.log 2>&1 || { grep -n -m 20 -B2 -A8 "error" /w/make.log | tail -60; exit 1; }
	so=$(find . -name "libmir1server.so.53" | head -n 1)
	aarch64-linux-gnu-strip --remove-section=.comment --remove-section=.note --strip-unneeded \
		-o /w/libmir1server.so.53 "$so"
'
LIB="$WORK/libmir1server.so.53"
sha256sum "$LIB"

# Exported on purpose by mir1-0003 (qtmir's qtmir-0004 calls it).
ADDED="MIR_SERVER_GIULIAC_1 mir_xwayland_set_shell_orientation@@MIR_SERVER_GIULIAC_1"

if [ -n "${REF:-}" ]; then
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
	mkdir -p "$OUT"
	install -m 644 "$LIB" "$OUT/libmir1server.so.53"
fi
