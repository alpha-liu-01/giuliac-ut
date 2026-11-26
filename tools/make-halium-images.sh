#!/bin/sh
# Make the Halium boot images for giuliac, as UBports' build tools do for a phone with an
# init_boot partition (deviceinfo_bootimg_has_init_boot_partition="true"):
#   out/images/boot.img       the Halium kernel only (out/kernel, tools/build-kernel.sh)
#   out/images/boot-ram.img   both in one image, for `fastboot boot`
#   out/images/boot-ram-kmsglog.img  the same, with giuliac.kmsglog (tools/read-kmsglog.sh)
#   out/images/init_boot.img  the Halium ramdisk: initramfs-tools-halium's "dynparts" initrd,
#                             then halium-gki's ramdisk-overlay, then ours (ramdisk-overlay/),
#                             then built files (with halium-gki's scripts/halium patched by
#                             ramdisk-patches/), each an LZ4 (legacy) cpio archive,
#                             concatenated; the later wins
# vendor_boot, dtbo and vbmeta stay stock. No AVB footer: vbmeta has verification off.
# Usage: sh tools/make-halium-images.sh
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$ROOT/third_party
OUT=$ROOT/out/images
WORK=$ROOT/out/halium-ramdisk
INITRD=$T/halium/initrd.img-touch-arm64
INITRD_SHA256=da1073d025e3ffca88b70463841509260e364771ce0733ed76a0b6eaf7eedc8e
GKI=$T/reference/halium-gki       # halium-gki at e05c1ebd (as the Pixel 6a port)
KERNEL=$ROOT/out/kernel/arch/arm64/boot/Image
INIT_BOOT_SIZE=8388608

echo "$INITRD_SHA256  $INITRD" | sha256sum -c --status || { echo "bad or missing $INITRD" >&2; exit 1; }
[ "$(git -C "$GKI" rev-parse HEAD)" = e05c1ebd0aab755747e6a0702ced130baeb42904 ] ||
	{ echo "halium-gki is not at e05c1ebd" >&2; exit 1; }
[ -f "$KERNEL" ] || { echo "no kernel: run tools/build-kernel.sh" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK" "$OUT" "$WORK/gen"
# Built files for the ramdisk: the reboot-to-bootloader helper of the debug boots
"$T/toolchain/clang-r563880c/bin/clang" --target=aarch64-linux-gnu -nostdlib -static -ffreestanding \
	-fno-builtin -O2 -fuse-ld=lld -o "$WORK/gen/giuliac-reboot-bootloader" \
	"$ROOT/tools/reboot-bootloader/reboot-bootloader.c"
chmod 755 "$WORK/gen/giuliac-reboot-bootloader"
# halium-gki's scripts/halium with ramdisk-patches/ applied (in the last archive, so it wins)
mkdir -p "$WORK/gen/scripts"
cp "$GKI/ramdisk-overlay/scripts/halium" "$WORK/gen/scripts/halium"
for p in "$ROOT"/ramdisk-patches/*.patch; do
	patch -s -d "$WORK/gen" -p1 <"$p" || { echo "patch failed: $p" >&2; exit 1; }
done
chmod 644 "$WORK/gen/scripts/halium"
gzip -dc "$INITRD" | lz4 -l -9 -q - "$WORK/ramdisk.lz4"
for dir in "$GKI/ramdisk-overlay" "$ROOT/ramdisk-overlay" "$WORK/gen"; do
	[ -d "$dir" ] || continue
	# Fixed owner and time, so the archive does not depend on this checkout
	(cd "$dir" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --reproducible --quiet) |
		lz4 -l -9 -q - "$WORK/part.lz4"
	cat "$WORK/part.lz4" >>"$WORK/ramdisk.lz4"
	rm "$WORK/part.lz4"
done

python3 -I "$ROOT/tools/mkbootimg-v4.py" --kernel "$KERNEL" -o "$OUT/boot.img"
python3 -I "$ROOT/tools/mkbootimg-v4.py" --ramdisk "$WORK/ramdisk.lz4" -o "$OUT/init_boot.img"
# For `fastboot boot` (RAM only): this bootloader runs a RAM image only when it carries a
# ramdisk, and then uses it instead of init_boot's (stage 1, test 1c and 1d)
python3 -I "$ROOT/tools/mkbootimg-v4.py" --kernel "$KERNEL" --ramdisk "$WORK/ramdisk.lz4" -o "$OUT/boot-ram.img"
# The same with the debug kernel log copy (ramdisk-overlay/scripts/init-top/giuliac-early)
python3 -I "$ROOT/tools/mkbootimg-v4.py" --kernel "$KERNEL" --ramdisk "$WORK/ramdisk.lz4" \
	--cmdline giuliac.kmsglog -o "$OUT/boot-ram-kmsglog.img"
# For flashing to boot: the kernel with the debug options of ramdisk-overlay/scripts
python3 -I "$ROOT/tools/mkbootimg-v4.py" --kernel "$KERNEL" --cmdline giuliac.kmsglog -o "$OUT/boot-debug.img"
python3 -I "$ROOT/tools/mkbootimg-v4.py" --kernel "$KERNEL" --cmdline giuliac.usbdisk -o "$OUT/boot-usbdisk.img"
size=$(stat -c %s "$OUT/init_boot.img")
[ "$size" -le "$INIT_BOOT_SIZE" ] || { echo "init_boot.img is $size bytes, over $INIT_BOOT_SIZE" >&2; exit 1; }
echo "init_boot.img: $size of $INIT_BOOT_SIZE bytes"
(cd "$OUT" && sha256sum boot.img init_boot.img boot-debug.img boot-usbdisk.img)
