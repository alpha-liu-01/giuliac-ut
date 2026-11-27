#!/bin/sh
# Builds nfcd's binder plugin shipped in the rootfs overlay
# (overlay/system/usr/lib/nfcd/plugins/binder.so), replacing the packaged nfcd-binder-plugin's.
# See docs/stage4-hardware.md, item 8.
#
#   sh tools/nfcd-binder-plugin/build.sh
#
# nfcd-binder-plugin at the version the packaged one is (1.2.1, 25a67ba), plus
# nfcd-binder-plugin-*.patch (power-on reported after coreInitialized and prediscover, which the
# NXP HAL needs), cross-built for Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries in
# Docker (no root, no qemu). The image builds on tools/biometryd's, which this script builds
# first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://github.com/mer-hybris/nfcd-binder-plugin.git
COMMIT=25a67ba
WORK=${WORK:-$ROOT/out/nfcd-binder-plugin-build}
OUT=$ROOT/overlay/system/usr/lib/nfcd/plugins
IMAGE=giuliac-nfcd-binder-plugin-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/nfcd-binder-plugin-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	cd /w/src
	# the Makefile calls pkg-config itself: point it at the arm64 .pc files
	PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig \
		make -j"$(nproc)" CC=aarch64-linux-gnu-gcc LD=aarch64-linux-gnu-gcc release >/dev/null
	aarch64-linux-gnu-strip -o /w/binder.so build/release/binder.so
'
mkdir -p "$OUT"
install -m 644 "$WORK/binder.so" "$OUT/binder.so"
sha256sum "$OUT/binder.so"
