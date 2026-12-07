#!/bin/sh
# Builds Xwayland 23.2.6 (/usr/bin/Xwayland, from Ubuntu's xwayland package, the X server Lomiri
# starts for X11 programs) with this directory's patches, shipped in the rootfs overlay
# (overlay/system/usr/bin/Xwayland), replacing the packaged one. The patches add a glamor backend
# for libhybris with DRI3 (X11 drawing on the GPU, and GPU clients' buffers taken without a copy);
# it is used only when Xwayland runs without -shm (device-info's XwaylandShm: false). They also
# give X11 games lower resolutions without the compositor's wp_viewporter, which Mir lacks: modes
# of the screen's shape, and a window in such a mode scaled to the output by Xwayland itself
# (xwayland-0005); and a picture a game presents smaller than its fullscreen window scaled to the
# window (xwayland-0006). And fingers on UTDeck's touch controls sent to UTDeck's input helper
# instead of the X client (xwayland-0007). And, rootful, the window's app id from XWAYLAND_APP_ID,
# -fullscreen without a viewport, and the window shown and hidden by the root window's
# _XWAYLAND_SHOWN with XWAYLAND_HIDDEN set, a close from the compositor only hiding it
# (xwayland-0008).
# tools/build-rootfs.sh stops if the root filesystem's packaged Xwayland is not the build these
# patches were made for. See docs/stage3-display-performance.md, items 19 and 20 (UTDeck's port
# items P7, P15, P16, P17 and P18).
#
#   sh tools/xwayland/build.sh                     patched, installed into the overlay
#   OUT=/some/dir sh tools/xwayland/build.sh       patched, somewhere else (a live test)
#   NOPATCH=1 sh tools/xwayland/build.sh           unpatched, left in $WORK only
#   REF=/path/Xwayland sh tools/xwayland/build.sh  also compares the build with REF (the packaged
#                                                  binary): the same needed libraries, and with
#                                                  NOPATCH=1 the same code and data, byte for byte;
#                                                  stops on a difference
#
# The source is what the installed package (2:23.2.6-1ubuntu0.8) was built from: upstream's
# 23.2.6 tarball and Ubuntu's debian tarball (debian/patches/series applied), from Launchpad,
# cross-built for Ubuntu 24.04 arm64 in Docker (no root, no qemu) against Ubuntu's arm64
# libraries, with Debian's build flags and debian/rules' configure options (meson's defaults and
# builder_addr).
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
LP=https://launchpad.net/ubuntu/+archive/primary/+sourcefiles/xwayland/2:23.2.6-1ubuntu0.8
ORIG=xwayland_23.2.6.orig.tar.xz
ORIG_SHA=1c9a366b4e7ccadba0f9bd313c59eae12d23bd72543b22a26eaf8b20835cfc6d
DEB=xwayland_23.2.6-1ubuntu0.8.debian.tar.xz
DEB_SHA=00c7667cf0109ee79c60b196d63db7ecc8baf45ed1d65263d85fc122bd699aba
WORK=${WORK:-$ROOT/out/xwayland-build}
OUT=${OUT:-$ROOT/overlay/system/usr/bin}
IMAGE=giuliac-xwayland-cross

rm -rf "$WORK"
mkdir -p "$WORK"
curl -sfL -o "$WORK/$ORIG" "$LP/$ORIG"
curl -sfL -o "$WORK/$DEB" "$LP/$DEB"
echo "$ORIG_SHA  $WORK/$ORIG" | sha256sum -c --quiet
echo "$DEB_SHA  $WORK/$DEB" | sha256sum -c --quiet
tar -xJf "$WORK/$ORIG" -C "$WORK"
mv "$WORK/xwayland-23.2.6" "$WORK/src"
tar -xJf "$WORK/$DEB" -C "$WORK/src"

# The package's patches, in debian/patches/series order.
grep -v -e '^#' -e '^[[:space:]]*$' "$WORK/src/debian/patches/series" | while read -r p; do
	patch -s -p1 -d "$WORK/src" --fuzz=0 <"$WORK/src/debian/patches/$p"
done
if [ -z "${NOPATCH:-}" ]; then
	for p in "$HERE"/xwayland-*.patch; do
		patch -s -p1 -d "$WORK/src" --fuzz=0 <"$p"
	done
fi

docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
	set -e
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all
	eval "$(dpkg-architecture -aarm64 -c dpkg-buildflags --export=sh 2>/dev/null)"
	# Built inside the source tree, as debhelper does, so the source paths in the binary (in
	# assert messages) are the same as the package'"'"'s.
	mkdir -p /w/src/obj-aarch64-linux-gnu
	cd /w/src/obj-aarch64-linux-gnu
	# The cross file takes the arm64 compiler, pkg-config and the build flags above.
	meson env2mfile --cross --debarch arm64 -o cross.ini 2>/dev/null
	unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS
	meson setup --cross-file cross.ini --wrap-mode=nodownload --buildtype=plain --prefix=/usr \
		--sysconfdir=/etc --localstatedir=/var --libdir=lib/aarch64-linux-gnu \
		-Dbuilder_addr=debian-x@lists.debian.org . .. >/w/setup.log 2>&1 \
		|| { tail -40 /w/setup.log; exit 1; }
	ninja -j"$(nproc)" hw/xwayland/Xwayland >/w/ninja.log 2>&1 \
		|| { grep -n -m 20 -B2 -A8 "error" /w/ninja.log | tail -60; exit 1; }
	aarch64-linux-gnu-strip --remove-section=.comment --remove-section=.note --strip-unneeded \
		-o /w/Xwayland hw/xwayland/Xwayland
'
BIN="$WORK/Xwayland"
sha256sum "$BIN"

if [ -n "${REF:-}" ]; then
	needed() { readelf -d "$1" | grep -E 'NEEDED' | awk '{print $NF}'; }
	needed "$REF" >"$WORK/ref.needed"
	needed "$BIN" >"$WORK/new.needed"
	if ! diff "$WORK/ref.needed" "$WORK/new.needed"; then
		echo "the build does not need the same libraries as the reference" >&2
		exit 1
	fi
	echo "needed libraries: the same as the reference's"
	if [ -n "${NOPATCH:-}" ]; then
		# Xwayland exports no symbols, so the unpatched build is compared section by section.
		# section FILE NAME: its bytes (readelf reads any architecture's ELF; objcopy may not).
		section() {
			f=$1
			set -- $(readelf -W -S "$f" | awk -v n="$2" '{for (i = 1; i < NF; i++) if ($i == n) print $(i + 3), $(i + 4)}')
			tail -c +$((0x$1 + 1)) "$f" | head -c $((0x$2))
		}
		# The data byte for byte; the code the same size. Its bytes may differ a little: Ubuntu
		# built the package with an earlier point release of the same compiler (for 2:23.2.6-1ubuntu0.8,
		# 49 bytes: a different register or operand order in a few instructions).
		for sec in .rodata .data .data.rel.ro .init_array .eh_frame .text; do
			section "$REF" "$sec" >"$WORK/ref$sec"
			section "$BIN" "$sec" >"$WORK/new$sec"
			if [ "$(stat -c %s "$WORK/ref$sec")" != "$(stat -c %s "$WORK/new$sec")" ]; then
				echo "$sec is not the size of the reference's" >&2
				exit 1
			fi
			if [ "$sec" != .text ] && ! cmp -s "$WORK/ref$sec" "$WORK/new$sec"; then
				echo "$sec differs from the reference's" >&2
				exit 1
			fi
		done
		echo "data (.rodata .data .data.rel.ro .init_array .eh_frame): byte for byte the reference's;" \
			".text: the same size, $(cmp -l "$WORK/ref.text" "$WORK/new.text" | wc -l) bytes differ"
	fi
fi

if [ -z "${NOPATCH:-}" ]; then
	mkdir -p "$OUT"
	install -m 755 "$BIN" "$OUT/Xwayland"
fi
