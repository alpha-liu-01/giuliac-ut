#!/bin/sh
# Build the Halium kernel for giuliac.
# Source: LineageOS android_kernel_oneplus_sm8650 at 3127ab97 (the stock kernel's commit) with
# kernel/patches/ (UBports' Halium commits) committed on top, branch giuliac-ut of the port's fork
# (github.com/alpha-liu-01/android_kernel_oneplus_sm8650), in third_party/kernel/sm8650
# (tools/fetch-inputs.sh).
# Config: the device tree's fragments (gki_defconfig, vendor/pineapple_GKI.config,
# vendor/oplus/pineapple_GKI.config), then kernel/halium-giuliac.config.
# Compiler: AOSP clang-r563880c, the stock kernel's.
# Usage: sh tools/build-kernel.sh [config|build]   (default: both)
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KDIR=$ROOT/third_party/kernel/sm8650
OUT=$ROOT/out/kernel
CLANG=$ROOT/third_party/toolchain/clang-r563880c/bin
STEP=${1:-all}
JOBS=${JOBS:-$(nproc)}

[ -x "$CLANG/clang" ] || { echo "missing $CLANG/clang" >&2; exit 1; }
export PATH="$CLANG:$PATH"
MAKE="make -C $KDIR O=$OUT ARCH=arm64 LLVM=1 LLVM_IAS=1 HOSTCC=clang HOSTCXX=clang++ -j$JOBS"
# The release string: 6.1.175-halium plus the git hash LOCALVERSION_AUTO appends
LV="LOCALVERSION=-halium"
# As the stock kernel: no user or host name of the build machine in the version string
export KBUILD_BUILD_USER=build-user KBUILD_BUILD_HOST=build-host

if [ "$STEP" = all ] || [ "$STEP" = config ]; then
	mkdir -p "$OUT"
	$MAKE $LV gki_defconfig
	(cd "$KDIR" && ARCH=arm64 scripts/kconfig/merge_config.sh -m -O "$OUT" "$OUT/.config" \
		arch/arm64/configs/vendor/pineapple_GKI.config \
		arch/arm64/configs/vendor/oplus/pineapple_GKI.config \
		"$ROOT/kernel/halium-giuliac.config")
	$MAKE $LV olddefconfig
	# Every option the fragment asks for must have survived olddefconfig
	bad=0
	grep -E '^(CONFIG_[A-Z0-9_]+=|# CONFIG_[A-Z0-9_]+ is not set)' "$ROOT/kernel/halium-giuliac.config" |
	while read -r line; do
		grep -qxF "$line" "$OUT/.config" || { echo "not applied: $line"; bad=1; }
	done
fi

if [ "$STEP" = all ] || [ "$STEP" = build ]; then
	$MAKE $LV Image modules
	ls -l "$OUT/arch/arm64/boot/Image" "$OUT/Module.symvers"
	strings "$OUT/arch/arm64/boot/Image" | grep -m1 '^Linux version'
fi
