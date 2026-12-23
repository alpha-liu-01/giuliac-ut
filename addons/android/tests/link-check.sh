#!/bin/bash
# Does a phone's vendor partition load in the generic Android image? On the build computer, without the
# phone: the image's own linkers, emulated (qemu-user and bubblewrap 0.11 or later), with the rules
# for which code may load which library that Android uses. It loads the graphics driver as Android's
# programs do, and Qualcomm's Codec2 service with its libraries. It shows missing libraries and
# symbols; whether the hardware then works, only the phone can tell.
#
# Usage: addons/android/tests/link-check.sh VENDOR OVERLAY
#   VENDOR    the vendor partition, unpacked (its ODM partition beside it, in VENDOR/../odm, if any)
#   OVERLAY   what waydroid-autoconfig wrote for it: <--root>/overlay/vendor
#   TREE      the tree the image was built in
#   IMAGES    out/waydroid-images-waydroid_arm64/ (default), with 32-bit code
#   LD_CONFIG /linkerconfig/ld.config.txt of the image, from a phone that runs it
#   WORK      a folder for the unpacked image (kept, default out/link-check)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
V=$(realpath "$1") O=$(realpath "$2")
: "${TREE:?}" "${LD_CONFIG:?}"
IMAGES=${IMAGES:-$ROOT/out/waydroid-images-waydroid_arm64}
W=${WORK:-$ROOT/out/link-check}
PRODUCT=$TREE/out/target/product/waydroid_arm64
if [ ! -f "$W/unpacked" ] || ! cmp -s "$W/unpacked" "$IMAGES/SHA256SUMS"; then
	mkdir -p "$W/system" "$W/vendor" "$W/bin" "$W/ld"
	fsck.erofs --extract="$W/system" --no-preserve --overwrite "$IMAGES/system.img" >/dev/null
	debugfs -R "rdump / $W/vendor" "$IMAGES/vendor.img" 2>/dev/null
	cp "$IMAGES/SHA256SUMS" "$W/unpacked"
fi
cp "$LD_CONFIG" "$W/ld/ld.config.txt"
CRT=$TREE/out/soong/.intermediates/bionic/libc
CLANG=$(ls -d "$TREE"/prebuilts/clang/host/linux-x86/clang-r*/bin/clang | tail -1)
build() { # bits, target, lib folder, Soong's name for it, linker
	"$CLANG" --target="$2" -nostdlib -fPIE -pie -fno-builtin -fuse-ld=lld -Wl,--dynamic-linker="$5" \
		-Wl,--allow-shlib-undefined -Wl,-z,max-page-size=16384 -o "$W/bin/link-check$1" \
		"$(ls "$CRT"/crtbegin_dynamic/"$4"{,_apex*}/crtbegin_dynamic.o 2>/dev/null | head -1)" \
		"$ROOT/addons/android/tests/link-check.c" \
		"$PRODUCT/apex/com.android.runtime/$3/bionic/"{libc,libdl,libdl_android}.so "$CRT/crtend_android/$4/crtend_android.o"
}
build 32 armv8a-linux-androideabi34 lib android_arm_armv8-a /system/bin/linker
build 64 aarch64-linux-android34 lib64 android_arm64_armv8-a /system/bin/linker64

args=(--tmpfs /)
for f in "$W"/system/*; do
	n=$(basename "$f")
	case $n in dev | proc | apex | vendor | linkerconfig | data | sys | tmp | odm_extra | vendor_extra) continue ;; esac
	if [ -L "$f" ]; then args+=(--symlink "$(readlink "$f")" "/$n"); elif [ -d "$f" ]; then args+=(--ro-bind "$f" "/$n"); fi
done
args+=(--proc /proc --dev /dev --tmpfs /data --tmpfs /tmp --ro-bind "$W/ld" /linkerconfig --ro-bind "$V" /vendor_extra
	--overlay-src "$W/vendor" --overlay-src "$O" --ro-overlay /vendor
	--ro-bind "$W/bin" /data/check --ro-bind "$W/bin" /data/nativetest/vendor) # [system], [vendor] in ld.config.txt
[ -d "$V/../odm" ] && args+=(--ro-bind "$V/../odm" /odm_extra)
for a in "$PRODUCT"/apex/*/; do args+=(--ro-bind "$a" "/apex/$(basename "$a")"); done
android() { env -i ${LIBRARIES:+LD_LIBRARY_PATH=$LIBRARIES} bwrap --unshare-pid --die-with-parent "${args[@]}" --chdir / "$@" 2>&1; }

bad=0
report() { # title, output, what each good line begins with, a line that shows it got to the end
	local n; n=$(grep -c "$3" <<<"$2" || true)
	echo "$1: $n loaded"
	grep -E '^FAIL|^CANNOT LINK|^scudo: |uncaught target signal' <<<"$2" | sort -u | sed 's/^/  /' && bad=1
	[ "$n" -gt 0 ] && grep -q "$4" <<<"$2" || { echo "  nothing loaded, or it did not get to the end"; bad=1; }
}
for bits in 32 64; do
	lib=lib; [ $bits = 64 ] && lib=lib64
	drivers=$(cd "$V" && ls -d $lib/egl/*_adreno.so $lib/hw/vulkan.*.so $lib/hw/*mapper@4*.so $lib/hw/gralloc.*.so 2>/dev/null | sed 's#^#/vendor_extra/#' || true)
	[ -n "$drivers" ] && report "$bits-bit graphics" "$(android /data/check/link-check$bits -x $drivers || true)" "^ok " "^all tried"
done
rc=$O/etc/init/init.host_qti_c2.rc
if [ -f "$rc" ]; then
	service=$(sed -n 's/^service [^ ]* \([^ ]*\).*/\1/p' "$rc")
	LIBRARIES=$(sed -n 's/^ *setenv LD_LIBRARY_PATH //p' "$rc")
	linker=/system/bin/linker64 bits=64 lib=lib64
	[ "$(od -An -tu1 -j4 -N1 "$V${service#/vendor_extra}" | tr -d ' ')" = 1 ] && linker=/system/bin/linker bits=32 lib=lib
	report "video codecs, the service ($bits-bit)" "$(android $linker --list "$service" || true)" " => /" "libc.so => "
	plugins=$(cd "$V/$lib" && ls | grep -E '^lib(qcodec2|qc2|codec2_(hidl@|vndk)).*\.so$' | grep -v audio | sed "s#^#/vendor_extra/$lib/#")
	report "video codecs, its libraries" "$(android /data/nativetest/vendor/link-check$bits -p -x $plugins || true)" "^ok " "^all tried"
fi
[ $bad = 0 ] && echo "all of it loads" || echo "NOT all of it loads"
exit $bad
