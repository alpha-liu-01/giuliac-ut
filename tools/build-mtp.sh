#!/bin/sh
# Builds usb_f_mtp.ko, the MTP gadget function behind /dev/mtp_usb, for this phone's kernel. Ubuntu
# Touch's mtp-server speaks MTP (Media Transfer Protocol, how a computer browses the phone's files)
# through /dev/mtp_usb, and usb-moded's MTP modes need the configfs function "mtp". The GKI kernel
# has neither: Android moved MTP to FunctionFS and dropped the driver. See docs/stage4-hardware.md,
# item 18.
#
#   sh tools/build-mtp.sh                the module in out/mtp-build/usb_f_mtp.ko
#   OUT=/some/dir sh tools/build-mtp.sh  installed there as well (tools/build-rootfs.sh does this)
#
# The source is Qualcomm's drivers/usb/gadget/function/f_mtp.c and include/uapi/linux/usb/f_mtp.h
# from msm-4.19 (CodeLinaro, kernel.lnx.4.19.r20-rel at 87ebecca), unchanged, in kernel/mtp, with
# kernel/mtp/*.patch (the port to 6.1). Built as an external module against the same kernel build
# as boot.img (out/kernel, tools/build-kernel.sh), as hci_vhci.ko and ntsync.ko are, so the kernel
# tree stays clean. Debug info stripped, then signed with that build's own key (unsigned, it would
# still load but mark the kernel tainted).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
T=$ROOT/third_party
K=$ROOT/out/kernel
B=${WORK:-$ROOT/out/mtp-build}
[ -f "$K/Module.symvers" ] || { echo "no out/kernel: run tools/build-kernel.sh" >&2; exit 1; }
rm -rf "$B"
mkdir -p "$B"
cp -r "$ROOT/kernel/mtp/drivers" "$ROOT/kernel/mtp/include" "$B/"
for p in "$ROOT"/kernel/mtp/*.patch; do patch -s -p1 -d "$B" <"$p"; done
mv "$B/drivers/usb/gadget/function/f_mtp.c" "$B/"
rm -r "$B/drivers"
# The driver includes <uapi/linux/usb/f_mtp.h>, which this 6.1 tree lacks (from the copy here), and
# the gadget's own "configfs.h" (from the kernel tree)
printf 'obj-m := usb_f_mtp.o\nusb_f_mtp-y := f_mtp.o\nccflags-y := -I$(src)/include -I$(srctree)/drivers/usb/gadget\n' >"$B/Kbuild"
PATH="$T/toolchain/clang-r563880c/bin:$PATH" make -s -C "$T/kernel/sm8650" O="$K" \
	ARCH=arm64 LLVM=1 LLVM_IAS=1 M="$B" modules >"$B/build.log" 2>&1 ||
	{ cat "$B/build.log" >&2; exit 1; }
if [ -s "$B/build.log" ]; then cat "$B/build.log" >&2; echo "usb_f_mtp: the build warned" >&2; exit 1; fi
KREL=$(cat "$K/include/config/kernel.release")
strings "$B/usb_f_mtp.ko" | grep -q "^vermagic=$KREL " ||
	{ echo "usb_f_mtp.ko is not from kernel $KREL" >&2; exit 1; }
"$T/toolchain/clang-r563880c/bin/llvm-strip" --strip-debug "$B/usb_f_mtp.ko"
"$K/scripts/sign-file" sha256 "$K/certs/signing_key.pem" "$K/certs/signing_key.x509" "$B/usb_f_mtp.ko"
tail -c 28 "$B/usb_f_mtp.ko" | grep -q '~Module signature appended~' ||
	{ echo "usb_f_mtp.ko: no signature" >&2; exit 1; }
chmod 644 "$B/usb_f_mtp.ko"
if [ -n "${OUT:-}" ]; then
	mkdir -p "$OUT"
	install -m 644 "$B/usb_f_mtp.ko" "$OUT/usb_f_mtp.ko"
fi
sha256sum "$B/usb_f_mtp.ko"
