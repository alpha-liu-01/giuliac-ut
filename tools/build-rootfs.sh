#!/bin/sh
# Build the Ubuntu Touch root filesystem for giuliac, without root on this computer:
#   out/rootfs/ubuntu.img       ext4: Ubuntu Touch 24.04-2.x with the Halium 16 image inside
#   out/rootfs/userdata-ut.img  ext4 for the userdata partition, with ubuntu.img at its root
#                               (UBports' "legacy" layout; the Halium initramfs grows it to the
#                               whole partition on the first boot)
# A release build writes the same two files to out/rootfs-release/ instead, so that
# tools/update-rootfs.sh (which sends out/rootfs/ubuntu.img) never sends a release image to the
# development phone, which would lose sudo without the passcode and the development USB mode.
# The steps follow UBports' system-image order: root filesystem, Halium image, device tarball
# (halium-gki's overlay, then ours), the libhybris packages (as the Pixel 6a port), then the
# variant files (devel only: overlay-devel/, which has adb without authorization, sudo without the
# passcode and the giuliac_dev USB mode, then this computer's ssh key, and in userdata-ut.img the
# flag that selects that USB mode; docs/stage5-release.md).
# Usage: sh tools/build-rootfs.sh [devel|release]   (default devel)
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$ROOT/third_party
VARIANT=${1:-devel}
case "$VARIANT" in release) OUT=$ROOT/out/rootfs-release ;; *) OUT=$ROOT/out/rootfs ;; esac
TREE=$OUT/tree
ROOTFS_TAR=$T/rootfs/ubuntu-touch-android9plus-rootfs-arm64.tar.gz
HALIUM_TAR=$T/rootfs/halium_halium_arm64.tar.xz
GKI=$T/reference/halium-gki
VNDSM=$T/reference/zumapro/overlay/system/usr/share/halium-overlay/vendor/bin/vndservicemanager
DEBS=$T/libhybris-26.04
UBUNTU_IMG_SIZE=${UBUNTU_IMG_SIZE:-6G}
USERDATA_IMG_SIZE=${USERDATA_IMG_SIZE:-8G}
# The Halium initramfs checks and grows userdata with e2fsprogs 1.43.4, which does not know
# these newer default features of this computer's mke2fs (1.47)
EXT4_OPTS="-t ext4 -b 4096 -O ^orphan_file,^metadata_csum_seed"
MKE2FS=/usr/sbin/mke2fs
DEBUGFS=/usr/sbin/debugfs

case "$VARIANT" in devel|release) ;; *) echo "variant: devel or release" >&2; exit 2;; esac
for f in "$ROOTFS_TAR" "$HALIUM_TAR" "$VNDSM" "$MKE2FS" "$DEBUGFS"; do
	[ -e "$f" ] || { echo "missing $f (tools/fetch-inputs.sh rootfs)" >&2; exit 1; }
done
[ "$(git -C "$GKI" rev-parse HEAD)" = e05c1ebd0aab755747e6a0702ced130baeb42904 ] ||
	{ echo "halium-gki is not at e05c1ebd" >&2; exit 1; }

# Files only (no directory entries, so the image's directories keep their modes), owned by
# root and not writable by group or others (Android's init skips such .rc files as
# "insecure": stage 2, first plain boot),
# as a tar stream from an overlay directory
files_of() {
	(cd "$1" && find . ! -type d -print0 | LC_ALL=C sort -z |
		tar -c --null -T - --owner=0 --group=0 --numeric-owner --mode=go-w)
}

rm -rf "$OUT"
mkdir -p "$TREE" "$OUT/extra"

# Generated files, not in git: the variant's (the ssh key is this computer's) and the built ones
GEN=$OUT/extra/system
mkdir -p "$GEN"
if [ "$VARIANT" = devel ]; then
	cp -a "$ROOT/overlay-devel/system/." "$GEN/"
	KEY=${SSH_PUBKEY:-$HOME/.ssh/id_ed25519.pub}
	if [ -f "$KEY" ]; then
		mkdir -p "$GEN/etc/ssh/authorized_keys.d"
		cp "$KEY" "$GEN/etc/ssh/authorized_keys.d/phablet"
		chmod 644 "$GEN/etc/ssh/authorized_keys.d/phablet"
		echo "ssh key for phablet: $KEY"
	fi
fi
# Both variants: the stand-in for the Tethering module's libcom.android.tethering.
# connectivity_native.so, which the vendor's nicmd needs (tools/stubs/connectivity_native.c),
# in /odm/lib64 through the Halium overlay (odm/lib64/.halium-overlay-dir: an overlayfs over it)
STUBLIB=$GEN/usr/share/halium-overlay/odm/lib64/libcom.android.tethering.connectivity_native.so
mkdir -p "$(dirname "$STUBLIB")"
"$T/toolchain/clang-r563880c/bin/clang" --target=aarch64-linux-android34 -shared -fPIC -O2 \
	-nostdlib -fuse-ld=lld -Wl,-soname,libcom.android.tethering.connectivity_native.so \
	-Wl,--version-script="$ROOT/tools/stubs/connectivity_native.map" -Wl,--hash-style=both \
	-Wl,-z,noexecstack -o "$STUBLIB" "$ROOT/tools/stubs/connectivity_native.c"
chmod 644 "$STUBLIB"
# Both variants: setcon() for Qualcomm's QMS, preloaded by the Halium overlay's qms.rc
# (tools/stubs/nosetcon.c; docs/stage4-hardware.md, item 12), in /odm/lib64 as above
NOSETCON=$GEN/usr/share/halium-overlay/odm/lib64/libgiuliac-nosetcon.so
"$T/toolchain/clang-r563880c/bin/clang" --target=aarch64-linux-android34 -shared -fPIC -O2 \
	-nostdlib -fuse-ld=lld -Wall -Wextra -Werror -Wl,-soname,libgiuliac-nosetcon.so \
	-Wl,--hash-style=both -Wl,-z,noexecstack -o "$NOSETCON" "$ROOT/tools/stubs/nosetcon.c"
chmod 644 "$NOSETCON"
# The APN database with Fizz's entries as the plain ones for 302/500 (ofono's apndb cannot
# match MVNOs: ofono.service.d/zz-giuliac-apndb.conf), from the root filesystem's own copy
mkdir -p "$GEN/usr/share/giuliac"
tar -xzf "$ROOTFS_TAR" -O --wildcards '*usr/share/lineageos-apndb/apns-conf.xml' >"$OUT/apns-conf.xml"
python3 -I "$ROOT/tools/apndb-prefer-mvno.py" "$OUT/apns-conf.xml" \
	"$GEN/usr/share/giuliac/apns-conf.xml" 302 500 gid 55
chmod 644 "$GEN/usr/share/giuliac/apns-conf.xml"
rm -f "$OUT/apns-conf.xml"
# ofono-binder-plugin-ext-qti 0.0.1 starts the IMS ringback tone on the wrong value (STOP for
# START): one byte, checked by SHA-256 (tools/patch-qti-ringback.py; the source patch for
# upstream is patches/ofono-binder-plugin-ext-qti/)
QTI_SO=usr/lib/aarch64-linux-gnu/ofono-sailfish/plugins/qtibinderpluginext.so
mkdir -p "$GEN/$(dirname "$QTI_SO")"
tar -xzf "$ROOTFS_TAR" -O --wildcards "*$QTI_SO" >"$OUT/qti.so"
python3 -I "$ROOT/tools/patch-qti-ringback.py" "$OUT/qti.so" "$GEN/$QTI_SO"
chmod 644 "$GEN/$QTI_SO"
rm -f "$OUT/qti.so"
# halium-gki's Android device rules without the OWNER= and GROUP= names this system does not
# know, which udev ignores with an error line each (about 300 a boot): the same owners, groups
# and modes, without those lines (tools/udev-rules-known-names.py; docs/stage5-release.md,
# "Boot errors"). Checked against the root filesystem's own passwd and group files
mkdir -p "$GEN/usr/lib/udev/rules.d"
tar -xzf "$ROOTFS_TAR" -O ./etc/passwd >"$OUT/passwd"
tar -xzf "$ROOTFS_TAR" -O ./etc/group >"$OUT/group"
for f in 70-qcom-common.rules 70-mtk-common.rules; do
	python3 -I "$ROOT/tools/udev-rules-known-names.py" "$OUT/passwd" "$OUT/group" \
		"$GKI/overlay/system/usr/lib/udev/rules.d/$f" "$GEN/usr/lib/udev/rules.d/$f"
	chmod 644 "$GEN/usr/lib/udev/rules.d/$f"
done
rm -f "$OUT/passwd" "$OUT/group"
# Lomiri's lock screen: fingerprint identification with the screen off, and haptic feedback
# (docs/stage4-hardware.md, item 6), from the root filesystem's own Greeter.qml; no fuzz, so a
# changed Lomiri stops the build instead of getting a misplaced change
GREETER=usr/share/lomiri/Greeter/Greeter.qml
mkdir -p "$GEN/$(dirname "$GREETER")"
tar -xzf "$ROOTFS_TAR" -O --wildcards "*$GREETER" >"$OUT/Greeter.qml"
patch --fuzz=0 -s -o "$GEN/$GREETER" "$OUT/Greeter.qml" "$ROOT"/patches/lomiri/0001-*.patch
chmod 644 "$GEN/$GREETER"
rm -f "$OUT/Greeter.qml"
# Lomiri's shell: its orientation handed to Mir through qtmir, so X11 programs get a landscape
# screen while Lomiri shows landscape (docs/stage3-display-performance.md, items 19 and 20; with
# tools/qtmir's qtmir-0004 and tools/mir1's mir1-0003); no fuzz, as above
SHELLQML=usr/share/lomiri/Shell.qml
tar -xzf "$ROOTFS_TAR" -O --wildcards "*$SHELLQML" >"$OUT/Shell.qml"
patch --fuzz=0 -s -o "$GEN/$SHELLQML" "$OUT/Shell.qml" "$ROOT"/patches/lomiri/0002-*.patch
chmod 644 "$GEN/$SHELLQML"
rm -f "$OUT/Shell.qml"
# The camera app: a 30/60 fps video setting (docs/stage4-hardware.md, item 7; the camera plugin
# from tools/qtubuntu-camera offers 60), the same way
CAMVF=usr/share/click/preinstalled/camera.ubports/4.2.1/qml/Viewfinder/ViewFinderOverlay.qml
mkdir -p "$GEN/$(dirname "$CAMVF")"
tar -xzf "$ROOTFS_TAR" -O "./$CAMVF" >"$OUT/ViewFinderOverlay.qml"
patch --fuzz=0 -s -o "$GEN/$CAMVF" "$OUT/ViewFinderOverlay.qml" "$ROOT"/patches/camera-app/0001-*.patch
chmod 644 "$GEN/$CAMVF"
rm -f "$OUT/ViewFinderOverlay.qml"
# BlueZ's main.conf with the kernel's LL privacy on, so the background scan for paired LE
# devices uses the controller's accept list instead of waking the phone for every advertisement
# nearby (docs/stage4-hardware.md, item 11); BlueZ reads no other main.conf
BTCONF=etc/bluetooth/main.conf
mkdir -p "$GEN/$(dirname "$BTCONF")"
tar -xzf "$ROOTFS_TAR" -O --wildcards "*$BTCONF" >"$OUT/main.conf"
patch --fuzz=0 -s -o "$GEN/$BTCONF" "$OUT/main.conf" "$ROOT"/patches/bluez/0001-*.patch
chmod 644 "$GEN/$BTCONF"
rm -f "$OUT/main.conf"
# Qt WebEngine's Chromium flags with --display=none, so Chromium does not take its X11 pixmap
# path from Xwayland's DRI3 and abort at the first page (Morph; docs/stage3-display-performance.md,
# items 19 and 20); lxc-android-config's own file, no fuzz
QWGPU=etc/profile.d/qtwebengine-gpu.sh
mkdir -p "$GEN/$(dirname "$QWGPU")"
tar -xzf "$ROOTFS_TAR" -O "./$QWGPU" >"$OUT/qtwebengine-gpu.sh"
patch --fuzz=0 -s -o "$GEN/$QWGPU" "$OUT/qtwebengine-gpu.sh" "$ROOT"/patches/lxc-android-config/0001-*.patch
chmod 644 "$GEN/$QWGPU"
rm -f "$OUT/qtwebengine-gpu.sh"
# /etc/environment with libhybris' static TLS setting, for the PAM sessions that get it nowhere else:
# adb shell 'command' (adbd-pam-session) and ssh with a command (docs/utcapture-port-items.md,
# item C2); no package's file, no fuzz
ENVF=etc/environment
mkdir -p "$GEN/$(dirname "$ENVF")"
tar -xzf "$ROOTFS_TAR" -O "./$ENVF" >"$OUT/environment"
patch --fuzz=0 -s -o "$GEN/$ENVF" "$OUT/environment" "$ROOT"/patches/environment/0001-*.patch
chmod 644 "$GEN/$ENVF"
rm -f "$OUT/environment"
# System Settings > Brightness with the refresh rate slider (overlay's /usr/share/giuliac/settings/,
# docs/stage3-display-performance.md, item 3), from the root filesystem's own page; no fuzz
LSSBRIGHT=usr/share/lomiri-system-settings/qml-plugins/brightness/PageComponent.qml
mkdir -p "$GEN/$(dirname "$LSSBRIGHT")"
tar -xzf "$ROOTFS_TAR" -O --wildcards "*$LSSBRIGHT" >"$OUT/PageComponent.qml"
patch --fuzz=0 -s -o "$GEN/$LSSBRIGHT" "$OUT/PageComponent.qml" "$ROOT"/patches/lomiri-system-settings/0001-*.patch
chmod 644 "$GEN/$LSSBRIGHT"
rm -f "$OUT/PageComponent.qml"
# Waydroid with a window per Android app: entries that show and turn, and Android in a user
# service (patches/waydroid/, docs/stage9-addons.md, W1 and W2), from the package's files; no fuzz
WDT=$OUT/waydroid-tools
rm -rf "$OUT/waydroid-tools"
mkdir -p "$WDT"
WDFILES=$(sed -n 's|^--- a/||p' "$ROOT"/patches/waydroid/*.patch | sort -u)
for f in $WDFILES; do
	mkdir -p "$WDT/$(dirname "$f")"
	tar -xzf "$ROOTFS_TAR" -O --occurrence=1 --wildcards "*$f" >"$WDT/$f"
done
for p in "$ROOT"/patches/waydroid/*.patch; do patch -d "$WDT" --fuzz=0 -s -p1 <"$p"; done
(cd "$WDT" && find . -type f -exec install -D -m 644 {} "$GEN/{}" \;)
rm -rf "$OUT/waydroid-tools"
# This phone's hardware for the Android image that every phone shares; Waydroid runs it before each
# start of Android (patches/waydroid/0005; docs/stage9-addons.md, W3)
install -D -m 755 "$ROOT/addons/android/autoconfig/waydroid-autoconfig" "$GEN/usr/libexec/waydroid-autoconfig"
# Android's vibrations with a strength of their own (giuliac-waydroid-vibrator.service)
install -D -m 755 "$ROOT/addons/android/vibration/waydroid-vibrator-bridge.py" "$GEN/usr/libexec/giuliac/waydroid-vibrator-bridge.py"
# Lomiri's QtMir.Application plugin: the overlay's copy (tools/qtmir/build.sh, two patches: Lomiri
# no longer deletes or rebinds textures Mir owns; docs/stage3-display-performance.md, item 11)
# replaces the packaged one. It was built from the package's own qtmir commit, so a different
# package stops the build instead of mixing two qtmir builds in Lomiri.
QTMIR=usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application/libqtmirapplicationplugin.so
QTMIR_STOCK_SHA=0bca91be435c6fb754ceeea0dfc59f5c12cc1878367261c76c7d803891074516
got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$QTMIR" | sha256sum | cut -d' ' -f1)
[ "$got" = "$QTMIR_STOCK_SHA" ] ||
	{ echo "the root filesystem's $QTMIR is $got, not the build tools/qtmir's patches were made for" >&2; exit 1; }
# qtmir's server library: the overlay's copy (tools/qtmir/build.sh, the same build, patch 0003: Lomiri
# no longer aborts when a window that minimized itself is activated, UTDeck's port item P13; patch
# 0004: Lomiri's orientation passed on to Mir, and fullscreen windows placed by it; patch 0005: the
# shell's first state for a window does not undo its client's own fullscreen, UTDeck's P14;
# docs/stage3-display-performance.md, items 11, 19 and 20) replaces the packaged one, from the same
# qtmir commit as the plugin above.
QTMIRSERVER=usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1
QTMIRSERVER_STOCK_SHA=0091f7ded4e3b8035bed7a3588cb54b0a1197d681ab6d59b69af3ec4aa041f46
got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$QTMIRSERVER" | sha256sum | cut -d' ' -f1)
[ "$got" = "$QTMIRSERVER_STOCK_SHA" ] ||
	{ echo "the root filesystem's $QTMIRSERVER is $got, not the build tools/qtmir's patch 0003 was made for" >&2; exit 1; }
# Mir's server library: the overlay's copy (tools/mir1/build.sh, four patches: no warning logged
# on every buffer attached to a subsurface, which was one line per frame of every Wine game; a
# buffer the surface's opaque region covers drawn without blending, with alpha 1; Xwayland's
# outputs turned while Lomiri shows landscape, with screen-sized X11 windows made fullscreen; and
# the state an X11 client asks for while its window is mapped kept, not undone;
# docs/stage3-display-performance.md, items 11, 19 and 20) replaces the packaged one. It was built from the
# package's own source (mir1 1.8.3, UBports' packaging at 5e637dbb), so a different package stops
# the build instead of mixing two Mir builds in Lomiri.
MIR1=usr/lib/aarch64-linux-gnu/libmir1server.so.53
MIR1_STOCK_SHA=86fec11056878dfac0e04d69fc0b256d5e5148392cfa82f564fe53b056ffe863
got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$MIR1" | sha256sum | cut -d' ' -f1)
[ "$got" = "$MIR1_STOCK_SHA" ] ||
	{ echo "the root filesystem's $MIR1 is $got, not the build tools/mir1's patch was made for" >&2; exit 1; }
# Xwayland: the overlay's copy (tools/xwayland/build.sh, four patches: a glamor backend for
# libhybris with DRI3, so X11 programs draw on the GPU and GPU clients' buffers are taken without
# a copy, opaque buffers for depth-24 windows, and depth-24 windows marked opaque so Present flips
# their clients' buffers again, which needs Mir's mir1-0002; docs/stage3-display-performance.md,
# items 19 and 20) replaces the packaged one. It is
# used because the overlay's deviceinfo sets XwaylandShm: false (UBports' wrapper adds -shm
# otherwise). It was built from the package's own source (2:23.2.6-1ubuntu0.8), so a different
# package stops the build instead of replacing a newer Xwayland with an older one.
XWAYLAND=usr/bin/Xwayland
XWAYLAND_STOCK_SHA=1fd212e3350847b6672ecf12da035df434566a78c4b50096fb233b19324152ab
got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$XWAYLAND" | sha256sum | cut -d' ' -f1)
[ "$got" = "$XWAYLAND_STOCK_SHA" ] ||
	{ echo "the root filesystem's $XWAYLAND is $got, not the build tools/xwayland's patches were made for" >&2; exit 1; }
# adbd: the overlay's copy (tools/adbd/build.sh, two patches: the file sync service no longer uses
# its PAM handle after freeing it, which made adbd segfault after a push or pull now and then; and
# after a disconnect adbd opens its USB endpoints again instead of waiting forever for a thread
# that has exited; docs/stage4-hardware.md, item 19) replaces the packaged one. It was built from
# the package's own source (1:14.0.0+r45, UBports' packaging at 6391ffe9), so a different package
# stops the build instead of mixing an older adbd with a newer adbd-pam-session and PAM services.
ADBD=usr/bin/adbd
ADBD_STOCK_SHA=794973fa9732ad1ec16d48f030907158857bcf6b79739d654e686848e84e8d4b
got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$ADBD" | sha256sum | cut -d' ' -f1)
[ "$got" = "$ADBD_STOCK_SHA" ] ||
	{ echo "the root filesystem's $ADBD is $got, not the build tools/adbd's patches were made for" >&2; exit 1; }
# The apps' Qt platform plugins, Qt 5 and Qt 6: the overlay's copies (tools/qtubuntu/build.sh, the
# screen's refresh rate reaches Qt; docs/stage3-display-performance.md, item 3, and items 19 and 20)
# replace the packaged ones. Both use Qt's private interfaces, which change with every Qt release,
# and were built from the packages' own qtubuntu commit (b4f0209) against their Qt (5.15.13 and
# 6.10.2), so a different package stops the build instead of an app loading a plugin built for
# another Qt.
for q in "qt5 af0545bad0f3b815f0ce4a419f8e06ea8799a0f910d588b8a8962ca7ac12a372" \
	"qt6 433aff7edaffb80fba89bd67e9c0362d39c765a0c8cea3337b349e79423d17cf"; do
	QPA=usr/lib/aarch64-linux-gnu/${q% *}/plugins/platforms/libqpa-ubuntumirclient.so
	got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$QPA" | sha256sum | cut -d' ' -f1)
	[ "$got" = "${q#* }" ] ||
		{ echo "the root filesystem's $QPA is $got, not the build tools/qtubuntu's patch was made for" >&2; exit 1; }
done
# Qt WebEngine's core library (Chromium included), built on this computer by
# tools/qtwebengine/build.sh (about 25 minutes; at 185 MB it is over GitHub's limit for a file, so
# it is not in overlay/): Chromium's frame timer at the screen's refresh rate
# (docs/stage3-display-performance.md, items 19 and 20). It replaces the packaged one and was built
# from the package's own source, so a different package stops the build: the installed resource
# packs and Qt WebEngine Quick and Widgets libraries must belong to the same build.
QWECORE=usr/lib/aarch64-linux-gnu/libQt6WebEngineCore.so.6.10.2
QWECORE_STOCK_SHA=b0ba2bccc5a4fbd2de165d8ac770c2d6e91b0dd04a3c75ec6d5be9aa619427a3
got=$(tar -xzf "$ROOTFS_TAR" -O --wildcards "*$QWECORE" | sha256sum | cut -d' ' -f1)
[ "$got" = "$QWECORE_STOCK_SHA" ] ||
	{ echo "the root filesystem's $QWECORE is $got, not the build tools/qtwebengine's patches were made for" >&2; exit 1; }
QWECORE_BUILT=$ROOT/out/qtwebengine/libQt6WebEngineCore.so.6.10.2
[ -f "$QWECORE_BUILT" ] || { echo "no $QWECORE_BUILT: run tools/qtwebengine/build.sh" >&2; exit 1; }
mkdir -p "$GEN/$(dirname "$QWECORE")"
install -m 644 "$QWECORE_BUILT" "$GEN/$QWECORE"
echo "Qt WebEngine core library: $(sha256sum "$GEN/$QWECORE" | cut -d' ' -f1)"
# hci_vhci.ko for bluebinder (giuliac-vhci.service): not among the stock modules, so it is
# built against the same kernel build as boot.img (out/kernel, tools/build-kernel.sh); its
# symbol checksums match the stock bluetooth.ko's (docs/stage4-hardware.md, item 2). The stock
# source with kernel/vhci/*.patch (legacy SCO setup for Bluetooth call audio: item 3; no HCI
# commands at suspend: item 11), as an external module, so the kernel tree stays clean (a
# changed tree would build a "-dirty" release that the running kernel refuses). Debug info
# stripped only.
[ -f "$ROOT/out/kernel/Module.symvers" ] || { echo "no out/kernel: run tools/build-kernel.sh" >&2; exit 1; }
VB=$OUT/vhci-build
rm -rf "$VB"
mkdir -p "$VB/drivers/bluetooth"
cp "$T/kernel/sm8650/drivers/bluetooth/hci_vhci.c" "$VB/drivers/bluetooth/"
for p in "$ROOT"/kernel/vhci/*.patch; do patch -s -p1 -d "$VB" <"$p"; done
mv "$VB/drivers/bluetooth/hci_vhci.c" "$VB/"
echo 'obj-m := hci_vhci.o' >"$VB/Kbuild"
PATH="$T/toolchain/clang-r563880c/bin:$PATH" make -s -C "$T/kernel/sm8650" O="$ROOT/out/kernel" \
	ARCH=arm64 LLVM=1 LLVM_IAS=1 M="$VB" modules >"$VB/build.log" 2>&1 ||
	{ cat "$VB/build.log" >&2; exit 1; }
VHCI=$VB/hci_vhci.ko
KREL=$(cat "$ROOT/out/kernel/include/config/kernel.release")
strings "$VHCI" | grep -q "^vermagic=$KREL " ||
	{ echo "hci_vhci.ko is not from kernel $KREL" >&2; exit 1; }
mkdir -p "$GEN/usr/lib/modules/giuliac"
"$T/toolchain/clang-r563880c/bin/llvm-strip" --strip-debug -o "$GEN/usr/lib/modules/giuliac/hci_vhci.ko" "$VHCI"
chmod 644 "$GEN/usr/lib/modules/giuliac/hci_vhci.ko"
# ntsync.ko, the driver behind /dev/ntsync (docs/stage3-display-performance.md, item 21): upstream's,
# built and signed by tools/build-ntsync.sh against the same kernel build. Loaded at every boot by
# giuliac-ntsync.service, once the session is up, with a guard against a boot loop.
OUT="$GEN/usr/lib/modules/giuliac" sh "$ROOT/tools/build-ntsync.sh" >/dev/null
# usb_f_mtp.ko, the MTP gadget function behind /dev/mtp_usb and usb-moded's MTP modes
# (docs/stage4-hardware.md, item 18): Qualcomm's f_mtp ported to 6.1, built and signed by
# tools/build-mtp.sh against the same kernel build. Loaded at every boot by giuliac-mtp.service,
# before usb-moded.
OUT="$GEN/usr/lib/modules/giuliac" sh "$ROOT/tools/build-mtp.sh" >/dev/null
# bluetooth.ko with kernel/bluetooth/*.patch (bonded game controllers no longer drop 5 s after
# they reconnect: docs/stage4-hardware.md, item 16), in place of the stock system_dlkm one
# through the Halium overlay (a file bind on /android/system_dlkm, which the container's
# /system_dlkm shares, before the vendor's system_dlkm_modprobe.sh loads it). The stock source
# with the patch, as an external module as above. Its exported interface must stay the stock
# one, as the stock hidp, rfcomm, hci_uart, btqca and others are bound to it by symbol
# checksums: the build stops if any checksum differs from the kernel build's own bluetooth.ko.
BB=$OUT/bluetooth-build
rm -rf "$BB"
mkdir -p "$BB/net/bluetooth"
cp "$T/kernel/sm8650/net/bluetooth/"*.c "$T/kernel/sm8650/net/bluetooth/"*.h "$BB/net/bluetooth/"
for p in "$ROOT"/kernel/bluetooth/*.patch; do patch -s -p1 -d "$BB" <"$p"; done
mv "$BB/net/bluetooth/"* "$BB/"
rmdir "$BB/net/bluetooth" "$BB/net"
# net/bluetooth/Makefile's bluetooth-y, with this kernel's options (BT_BREDR, BT_LE, BT_DEBUGFS)
cat >"$BB/Kbuild" <<'EOF'
obj-m := bluetooth.o
bluetooth-y := af_bluetooth.o hci_core.o hci_conn.o hci_event.o mgmt.o \
	hci_sock.o hci_sysfs.o l2cap_core.o l2cap_sock.o smp.o lib.o \
	ecdh_helper.o hci_request.o mgmt_util.o mgmt_config.o hci_codec.o \
	eir.o hci_sync.o sco.o iso.o hci_debugfs.o
EOF
PATH="$T/toolchain/clang-r563880c/bin:$PATH" make -s -C "$T/kernel/sm8650" O="$ROOT/out/kernel" \
	ARCH=arm64 LLVM=1 LLVM_IAS=1 M="$BB" modules >"$BB/build.log" 2>&1 ||
	{ cat "$BB/build.log" >&2; exit 1; }
strings "$BB/bluetooth.ko" | grep -q "^vermagic=$KREL " ||
	{ echo "bluetooth.ko is not from kernel $KREL" >&2; exit 1; }
awk -F'\t' '$3 == "net/bluetooth/bluetooth" {print $2, $1}' "$ROOT/out/kernel/Module.symvers" |
	LC_ALL=C sort >"$BB/crc-kernel.txt"
awk -F'\t' '{print $2, $1}' "$BB/Module.symvers" | LC_ALL=C sort >"$BB/crc-module.txt"
[ -s "$BB/crc-kernel.txt" ] && cmp -s "$BB/crc-kernel.txt" "$BB/crc-module.txt" ||
	{ echo "bluetooth.ko's exported symbol checksums differ from the stock interface" >&2; exit 1; }
BTKO=$GEN/usr/share/halium-overlay/android/system_dlkm/lib/modules/android16-6.1/bluetooth.ko
mkdir -p "$(dirname "$BTKO")"
"$T/toolchain/clang-r563880c/bin/llvm-strip" --strip-debug -o "$BTKO" "$BB/bluetooth.ko"
chmod 644 "$BTKO"
# OnePlus's horae (the surface temperature estimate that OnePlus's charger, touch daemon and kernel
# read: docs/stage3-display-performance.md, item 23): a system-side program that Halium's system image
# lacks, from crDroid 12.12's own system_ext (tools/extract-crdroid-horae.sh, checked file by file),
# merged into the container's /system_ext through the Halium overlay (bin, lib64 and etc have
# .halium-overlay-dir; overlay/.../system_ext/etc/init/giuliac-horae.rc turns it on)
sh "$ROOT/tools/extract-crdroid-horae.sh"
HSE=$GEN/usr/share/halium-overlay/android/system/system_ext
install -D -m 755 "$ROOT/out/crdroid-horae/bin/horae" "$HSE/bin/horae"
for f in "$ROOT"/out/crdroid-horae/lib64/*.so; do install -D -m 644 "$f" "$HSE/lib64/$(basename "$f")"; done
for f in "$ROOT"/out/crdroid-horae/etc/horae/*.conf; do install -D -m 644 "$f" "$HSE/etc/horae/$(basename "$f")"; done
install -D -m 644 "$ROOT/out/crdroid-horae/etc/init/horae.rc" "$HSE/etc/init/horae.rc"

# libgiuliac-hfd-feedback.so for hfd-service (LD_PRELOAD, zz-giuliac-haptics.conf): short
# vibrations as the vibrator HAL's click effect (tools/hfd-feedback/hfd-feedback.c). For glibc,
# without a sysroot: the source declares the few functions it uses.
mkdir -p "$GEN/usr/lib/giuliac"
"$T/toolchain/clang-r563880c/bin/clang" --target=aarch64-linux-gnu -shared -fPIC -O2 -nostdlib \
	-fuse-ld=lld -Wall -Wextra -Werror -Wl,-soname,libgiuliac-hfd-feedback.so -Wl,--hash-style=both \
	-Wl,-z,noexecstack -o "$GEN/usr/lib/giuliac/libgiuliac-hfd-feedback.so" \
	"$ROOT/tools/hfd-feedback/hfd-feedback.c"
chmod 644 "$GEN/usr/lib/giuliac/libgiuliac-hfd-feedback.so"

# /usr/lib/clock-epoch, stamped with the build time: systemd (PID 1) moves the clock forward to
# its mtime at boot. Until the network time at about 35 s the clock is the raw RTC (Oct 15 2026),
# so the start of every boot was logged six weeks in the past, and journald, at its size limit,
# deleted those files first as the oldest: the journal lost the first 35 s of each boot
# (docs/stage4-hardware.md, item 3).
mkdir -p "$GEN/usr/lib"
: >"$GEN/usr/lib/clock-epoch"
chmod 644 "$GEN/usr/lib/clock-epoch"

# umask 022: directories that tar creates for overlay files get 0755 (with this computer's
# umask 002 they were group-writable, and sshd's StrictModes then refused the key in
# /etc/ssh/authorized_keys.d: stage 2)
fakeroot sh -eu -c 'umask 022
	TREE=$1 ROOTFS_TAR=$2 HALIUM_TAR=$3 GKI=$4 OVERLAY=$5 DEBS=$6 VNDSM=$7 GEN=$8
	files_of() { (cd "$1" && find . ! -type d -print0 | LC_ALL=C sort -z |
		tar -c --null -T - --owner=0 --group=0 --numeric-owner --mode=go-w); }
	# --numeric-owner: by name, tar would map system users to the host'"'"'s IDs
	tar --numeric-owner -xzf "$ROOTFS_TAR" -C "$TREE"
	tar -xJf "$HALIUM_TAR" -O system/var/lib/lxc/android/android-rootfs.img \
		>"$TREE/var/lib/lxc/android/android-rootfs.img"
	chmod 644 "$TREE/var/lib/lxc/android/android-rootfs.img"
	files_of "$GKI/overlay/system" | tar -x --numeric-owner -C "$TREE"
	files_of "$OVERLAY/system" | tar -x --numeric-owner -C "$TREE"
	for deb in "$DEBS"/*.deb; do dpkg-deb -x "$deb" "$TREE"; done
	install -D -m 755 "$VNDSM" "$TREE/usr/share/halium-overlay/vendor/bin/vndservicemanager"
	files_of "$GEN" | tar -x --numeric-owner -C "$TREE"
	chown -R 0:0 "$TREE/usr/share/halium-overlay"
	/usr/sbin/mke2fs $9 -L ubuntu -d "$TREE" -F "${10}" "${11}" >/dev/null
' sh "$TREE" "$ROOTFS_TAR" "$HALIUM_TAR" "$GKI" "$ROOT/overlay" "$DEBS" "$VNDSM" "$GEN" \
	"$EXT4_OPTS" "$OUT/ubuntu.img" "$UBUNTU_IMG_SIZE"

# fakeroot does not carry file capabilities into mke2fs: set the archive's
# security.capability values directly in the image (as stone's build).
python3 -I - "$ROOTFS_TAR" <<'EOF' | while read -r path hex; do
import sys, tarfile
for m in tarfile.open(sys.argv[1]):
    v = m.pax_headers.get("SCHILY.xattr.security.capability")
    if v is not None:
        print(m.name.lstrip("."), v.encode("utf-8", "surrogateescape").hex())
EOF
	printf '%s' "$hex" | xxd -r -p >"$OUT/cap"
	$DEBUGFS -w -R "ea_set -f $OUT/cap $path security.capability" "$OUT/ubuntu.img" 2>/dev/null
	echo "capability $path"
done
rm -f "$OUT/cap"

# Checks, read from the image itself
has() { $DEBUGFS -R "stat $1" "$OUT/ubuntu.img" 2>/dev/null | grep -q '^Inode:'; }
for f in /usr/lib/aarch64-linux-gnu/libhybris/linker/q.so /var/lib/lxc/android/android-rootfs.img \
	/usr/share/halium-overlay/vendor/bin/vndservicemanager /etc/os-release; do
	has "$f" || { echo "missing in ubuntu.img: $f" >&2; exit 1; }
done
for dir in "$ROOT/overlay/system" "$GEN"; do
	(cd "$dir" && find . ! -type d) | while read -r f; do
		if [ -L "$dir/$f" ]; then
			# A symlink (such as usb-moded's dyn-modes into /run): compare the target only
			got=$($DEBUGFS -R "stat /${f#./}" "$OUT/ubuntu.img" 2>/dev/null | sed -n 's/^Fast link dest: "\(.*\)"$/\1/p')
			[ "$got" = "$(readlink "$dir/$f")" ] ||
				{ echo "symlink differs in ubuntu.img: /${f#./} -> '$got'" >&2; exit 1; }
			continue
		fi
		$DEBUGFS -R "cat /${f#./}" "$OUT/ubuntu.img" 2>/dev/null | cmp -s - "$dir/$f" ||
			{ echo "differs in ubuntu.img: /${f#./}" >&2; exit 1; }
		# Android's init skips .rc files writable by group or others
		mode=$($DEBUGFS -R "stat /${f#./}" "$OUT/ubuntu.img" 2>/dev/null | sed -n 's/.*Mode: *\([0-7]*\).*/\1/p')
		case "$mode" in *[2367][0-7]|*[2367]) echo "group/other-writable in ubuntu.img: /${f#./} ($mode)" >&2; exit 1 ;; esac
	done
done
# Release images: none of the development files. A file the root filesystem also has (such as
# /etc/default/adbd) may be there, with the root filesystem's own content.
if [ "$VARIANT" = release ]; then
	(cd "$ROOT/overlay-devel/system" && find . ! -type d) | while read -r f; do
		if $DEBUGFS -R "cat /${f#./}" "$OUT/ubuntu.img" 2>/dev/null | cmp -s - "$ROOT/overlay-devel/system/$f"; then
			echo "development file in a release ubuntu.img: /${f#./}" >&2
			exit 1
		fi
	done
	for f in /etc/ssh/authorized_keys.d/phablet /etc/sudoers.d/90-giuliac-devel \
		/usr/lib/systemd/system/giuliac-usb-dev.service; do
		if has "$f"; then
			echo "development file in a release ubuntu.img: $f" >&2
			exit 1
		fi
	done
	echo "release: no development files in ubuntu.img"
fi
$DEBUGFS -R "stat /var/lib/lxc/android/android-rootfs.img" "$OUT/ubuntu.img" 2>/dev/null | sed -n 's/.*\(User: .*\)/\1/p' | head -1
/usr/sbin/dumpe2fs -h "$OUT/ubuntu.img" 2>/dev/null | grep -E '^(Filesystem features|Block count|Free blocks)'

# The userdata image: ubuntu.img at its root
mkdir -p "$OUT/userdata"
mv "$OUT/ubuntu.img" "$OUT/userdata/ubuntu.img"
# Development images: /userdata/.giuliac-usb-dev makes giuliac-usb-dev.service select the
# giuliac_dev USB mode once usb-moded's rescue mode ends (as lightdm starts): USB networking at
# 10.15.19.82, ssh on port 8022 and adb together. (It replaced UBports' .force-ssh, whose
# developer_mode has no adb, and whose single set_mode was refused while usb-moded was busy.)
[ "$VARIANT" = devel ] && : >"$OUT/userdata/.giuliac-usb-dev"
fakeroot sh -c 'chown 0:0 "$1"/ubuntu.img "$1"/.giuliac-* 2>/dev/null; chmod 644 "$1/ubuntu.img" && /usr/sbin/mke2fs $2 -L userdata -d "$1" -F "$3" "$4" >/dev/null' \
	sh "$OUT/userdata" "$EXT4_OPTS" "$OUT/userdata-ut.img" "$USERDATA_IMG_SIZE"
mv "$OUT/userdata/ubuntu.img" "$OUT/ubuntu.img"
rm -f "$OUT/userdata/.giuliac-usb-dev"
rmdir "$OUT/userdata"
rm -rf "$TREE"
(cd "$OUT" && sha256sum ubuntu.img userdata-ut.img)
