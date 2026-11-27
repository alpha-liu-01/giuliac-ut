#!/bin/sh
# Builds the libncicore shipped in the rootfs overlay
# (overlay/system/usr/lib/aarch64-linux-gnu/libncicore.so.1.1.32), replacing the packaged one
# (the package's symlinks libncicore.so.1 and .so.1.1 point to it). See docs/stage4-hardware.md,
# item 8.
#
#   sh tools/libncicore/build.sh
#
# libncicore at the version the packaged one is (1.1.32, 2e91ac7), plus libncicore-*.patch
# (reader/writer mode polls passively only: the NXP SN220 rejects a discovery with the active
# poll modes), cross-built for Ubuntu 24.04 arm64 in Docker, with tools/nfcd-binder-plugin's
# image (which this script builds first if it is missing).
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://github.com/mer-hybris/libncicore.git
COMMIT=2e91ac7
WORK=${WORK:-$ROOT/out/libncicore-build}
OUT=$ROOT/overlay/system/usr/lib/aarch64-linux-gnu
IMAGE=giuliac-nfcd-binder-plugin-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/libncicore-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker image inspect "$IMAGE" >/dev/null 2>&1 ||
	docker build -q -t "$IMAGE" "$ROOT/tools/nfcd-binder-plugin" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	cd /w/src
	# the Makefile calls pkg-config and strip itself: the arm64 .pc files, the arm64 strip
	mkdir -p /tmp/bin && ln -sf /usr/bin/aarch64-linux-gnu-strip /tmp/bin/strip
	PATH=/tmp/bin:$PATH PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig \
		make -j"$(nproc)" CC=aarch64-linux-gnu-gcc LD=aarch64-linux-gnu-gcc release >/dev/null
	aarch64-linux-gnu-strip -o /w/libncicore.so.1.1.32 build/release/libncicore.so.1.1.32
'
mkdir -p "$OUT"
install -m 644 "$WORK/libncicore.so.1.1.32" "$OUT/libncicore.so.1.1.32"
sha256sum "$OUT/libncicore.so.1.1.32"
