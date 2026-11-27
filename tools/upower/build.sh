#!/bin/sh
# Builds the upowerd shipped in the rootfs overlay (overlay/system/usr/libexec/upowerd),
# replacing the packaged upower's. See docs/stage4-hardware.md, item 9.
#
#   sh tools/upower/build.sh
#
# UPower at the version the packaged one is (1.90.3, which Ubuntu's 1.90.3-1 ships without
# patches), plus upower-*.patch (two udev properties that declare a battery driver's odd
# charge_now and current_now, which the udev rule
# overlay/system/usr/lib/udev/rules.d/60-giuliac-battery.rules sets for OPlus's driver),
# cross-built for Ubuntu 24.04 arm64 in Docker with Ubuntu's paths and hardening flags. The
# image builds on tools/biometryd's, which this script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.freedesktop.org/upower/upower.git
COMMIT=a9fb6d5fa04537f31da01e8f76213fbb2fa387b8
WORK=${WORK:-$ROOT/out/upower-build}
OUT=$ROOT/overlay/system/usr/libexec
IMAGE=giuliac-upower-cross
rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
for p in "$HERE"/upower-*.patch; do
	git -C "$WORK/src" -c user.name=giuliac -c user.email=giuliac@localhost am -q "$p"
done
docker image inspect giuliac-biometryd-cross >/dev/null 2>&1 ||
	docker build -q -t giuliac-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	cd /w/src
	cat > /w/cross.ini <<EOF
[binaries]
c = '"'"'aarch64-linux-gnu-gcc'"'"'
ar = '"'"'aarch64-linux-gnu-ar'"'"'
strip = '"'"'aarch64-linux-gnu-strip'"'"'
pkg-config = '"'"'pkg-config'"'"'
[properties]
pkg_config_libdir = ['"'"'/usr/lib/aarch64-linux-gnu/pkgconfig'"'"', '"'"'/usr/share/pkgconfig'"'"']
[host_machine]
system = '"'"'linux'"'"'
cpu_family = '"'"'aarch64'"'"'
cpu = '"'"'aarch64'"'"'
endian = '"'"'little'"'"'
EOF
	# Ubuntu'"'"'s compiler and linker flags for an arm64 package (hardening=+all, as debian/rules)
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all DEB_HOST_ARCH=arm64
	export CFLAGS="$(dpkg-buildflags --get CFLAGS) $(dpkg-buildflags --get CPPFLAGS)"
	export LDFLAGS="$(dpkg-buildflags --get LDFLAGS)"
	meson setup build --cross-file /w/cross.ini --buildtype=plain --prefix=/usr \
		--sysconfdir=/etc --localstatedir=/var --libdir=lib/aarch64-linux-gnu --libexecdir=libexec \
		-Dman=false -Dgtk-doc=false -Dintrospection=disabled -Didevice=enabled \
		-Dsystemdsystemunitdir=/usr/lib/systemd/system -Dudevrulesdir=/usr/lib/udev/rules.d \
		-Dudevhwdbdir=/usr/lib/udev/hwdb.d >/dev/null
	ninja -C build src/upowerd >/dev/null
	aarch64-linux-gnu-strip -o /w/upowerd build/src/upowerd
'
mkdir -p "$OUT"
install -m 755 "$WORK/upowerd" "$OUT/upowerd"
sha256sum "$OUT/upowerd"
