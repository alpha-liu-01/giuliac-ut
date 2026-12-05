#!/bin/sh
# Builds the adbd shipped in the rootfs overlay (overlay/system/usr/bin/adbd), replacing the
# packaged one, with this directory's patches (docs/stage4-hardware.md, item 19): the file sync
# service (adb push, adb pull) no longer uses its PAM handle after freeing it, which made adbd
# segfault now and then after a sync and take USB down with it (adbd-0001); and after a disconnect
# adbd no longer waits forever for its USB worker thread, which glibc's pthread_kill does not report
# as gone the way Android's does, so it opens its endpoints again (adbd-0002). tools/build-rootfs.sh
# stops if the root filesystem's packaged adbd is not the build these patches were made for.
#
#   sh tools/adbd/build.sh                          patched, installed into the overlay
#   OUT=/some/dir sh tools/adbd/build.sh            patched, somewhere else (a live test)
#   NOPATCH=1 sh tools/adbd/build.sh                unpatched, left in $WORK only
#   REF=/path/adbd sh tools/adbd/build.sh           also compares the build's dynamic symbols and
#                                                   needed libraries with REF (the packaged adbd)
#
# The source is what the installed package (1:14.0.0+r45-0ubports1+0~20260505122413.7
# +ubports24.04.2~1.gbp6391ff) was built from: Android's packages/modules/adb at android-14.0.0_r45
# with UBports' packaging/adbd at 6391ffe9 applied (debian/patches/series), cross-built for Ubuntu
# 24.04 arm64 in Docker with Clang as debian/rules does, with Debian's build flags and the
# package's version string. Only adbd is built (not adbd-pam-session, which is unchanged).
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
SRC_REPO=https://android.googlesource.com/platform/packages/modules/adb
SRC_TAG=android-14.0.0_r45
SRC_COMMIT=b8016a7210eba240788f262e1e4214576aa6fdd8
PKG_REPO=https://gitlab.com/ubports/development/core/packaging/adbd.git
PKG_COMMIT=6391ffe9e12162de349fe595fdf8d92b5cbf443f
VERSION=1:14.0.0+r45-0ubports1+0~20260505122413.7+ubports24.04.2~1.gbp6391ff
WORK=${WORK:-$ROOT/out/adbd-build}
OUT=${OUT:-$ROOT/overlay/system/usr/bin}
IMAGE=giuliac-adbd-cross

rm -rf "$WORK"
mkdir -p "$WORK"
git -c advice.detachedHead=false clone -q --depth 1 -b "$SRC_TAG" "$SRC_REPO" "$WORK/src"
[ "$(git -C "$WORK/src" rev-parse HEAD)" = "$SRC_COMMIT" ] ||
	{ echo "$SRC_TAG is not $SRC_COMMIT" >&2; exit 1; }
git clone -q "$PKG_REPO" "$WORK/pkg"
git -C "$WORK/pkg" checkout -q "$PKG_COMMIT"
cp -r "$WORK/pkg/debian" "$WORK/src/debian"

# The package's patches, in debian/patches/series order.
grep -v -e '^#' -e '^[[:space:]]*$' "$WORK/src/debian/patches/series" | while read -r p; do
	patch -s -p1 -d "$WORK/src" --fuzz=0 <"$WORK/src/debian/patches/$p"
done
if [ -z "${NOPATCH:-}" ]; then
	for p in "$HERE"/adbd-*.patch; do
		patch -s -p1 -d "$WORK/src" --fuzz=0 <"$p"
	done
fi

docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" -e VERSION="$VERSION" "$IMAGE" sh -c '
	set -e
	cd /w/src
	# debian/rules: its flags on top of Debian'"'"'s for an arm64 package, Clang for both compilers
	export DEB_HOST_ARCH=arm64 DEB_HOST_MULTIARCH=aarch64-linux-gnu DEB_VERSION="$VERSION"
	export DEB_CFLAGS_MAINT_APPEND="-fPIC -gdwarf-4"
	export DEB_CXXFLAGS_MAINT_APPEND="-fPIC -std=c++2a -gdwarf-4"
	export DEB_CPPFLAGS_MAINT_APPEND="-DNDEBUG -UDEBUG -I/usr/include/android"
	export DEB_LDFLAGS_MAINT_APPEND="-fPIC"
	export CFLAGS="$(dpkg-buildflags --get CFLAGS)" CXXFLAGS="$(dpkg-buildflags --get CXXFLAGS)"
	export CPPFLAGS="$(dpkg-buildflags --get CPPFLAGS)" LDFLAGS="$(dpkg-buildflags --get LDFLAGS)"
	export CC="clang -target aarch64-linux-gnu" CXX="clang++ -target aarch64-linux-gnu"
	export PKG_CONFIG=pkg-config PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
	mkdir -p debian/out
	(cd proto && find . -name "*.proto" -exec protoc --cpp_out=. {} \;)
	make -f debian/adbd.mk -j"$(nproc)" >/w/make.log 2>&1 ||
		{ grep -n -m 20 -B2 -A8 "error" /w/make.log | tail -60; exit 1; }
	aarch64-linux-gnu-strip --remove-section=.comment --remove-section=.note --strip-unneeded \
		-o /w/adbd debian/out/adbd
'
BIN="$WORK/adbd"
sha256sum "$BIN"

if [ -n "${REF:-}" ]; then
	syms() { nm -D "$1" | awk '{print $NF}' | sort -u; }
	dyn() { readelf -d "$1" | grep -E 'NEEDED|RUNPATH|SONAME' | awk '{print $NF}'; }
	syms "$REF" >"$WORK/ref.syms"
	syms "$BIN" >"$WORK/new.syms"
	dyn "$REF" >"$WORK/ref.dyn"
	dyn "$BIN" >"$WORK/new.dyn"
	echo "dynamic symbols: $(wc -l <"$WORK/ref.syms") in the reference, $(wc -l <"$WORK/new.syms") in the build"
	if ! diff "$WORK/ref.syms" "$WORK/new.syms" >"$WORK/syms.diff" || ! diff "$WORK/ref.dyn" "$WORK/new.dyn"; then
		head -20 "$WORK/syms.diff"
		echo "the build does not match the reference" >&2
		exit 1
	fi
	echo "dynamic symbols, needed libraries and runpath match the reference"
fi

if [ -z "${NOPATCH:-}" ]; then
	mkdir -p "$OUT"
	install -m 755 "$BIN" "$OUT/adbd"
fi
