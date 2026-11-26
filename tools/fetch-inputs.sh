#!/bin/sh
# Fetch and check every input of the giuliac port into third_party/.
# Files are pinned by SHA-256, git sources by commit. A file that is already there and matches
# is not downloaded again. Usage: sh tools/fetch-inputs.sh [crdroid|kernel|toolchain|rootfs|all]
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$ROOT/third_party
WHAT=${1:-all}

fetch() { # fetch URL FILE SHA256
	url=$1 file=$2 sum=$3
	mkdir -p "$(dirname "$file")"
	if [ -f "$file" ] && echo "$sum  $file" | sha256sum -c --status; then
		echo "ok     ${file#$T/}"
		return
	fi
	echo "fetch  ${file#$T/}"
	curl -sL --fail --retry 3 -o "$file.part" "$url"
	echo "$sum  $file.part" | sha256sum -c --status || { echo "checksum mismatch: $file" >&2; exit 1; }
	mv "$file.part" "$file"
}

git_at() { # git_at URL DIR COMMIT
	url=$1 dir=$2 commit=$3
	# Present when the pinned commit is in the checkout (HEAD may be our branch on top of it)
	if [ -d "$dir/.git" ] && git -C "$dir" cat-file -e "$commit^{commit}" 2>/dev/null; then
		echo "ok     ${dir#$T/} has ${commit%${commit#????????????}}"
		return
	fi
	[ -d "$dir/.git" ] || git init -q "$dir"
	echo "fetch  ${dir#$T/} at ${commit%${commit#????????????}}"
	git -C "$dir" fetch -q --depth 1 "$url" "$commit"
	git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD
}

SF=https://sourceforge.net/projects/crdroid/files/giuliac/12.x
if [ "$WHAT" = all ] || [ "$WHAT" = crdroid ]; then
	# crDroid 12.12 (2026-09-15), the build on the phone (stage 0, item 3)
	fetch "$SF/crDroidAndroid-16.0-20260915-giuliac-v12.12.zip/download" \
		"$T/crdroid/crDroidAndroid-16.0-20260915-giuliac-v12.12.zip" \
		59b96fb998dd288e4183cbda4db2310cb8e51a7c87e843305ed57f7918d92b48
	while read -r name sum; do
		fetch "$SF/recovery/20260915-$name.img/download" "$T/crdroid/20260915-$name.img" "$sum"
	done <<-EOF
	boot 90e02a62a46e94a274de150c89de644fc0c6218956e7595832fcf80c7a9f33c0
	init_boot 4100071c32c199df836d0223913b08166be275e1c184c3eac6aede7e162daf94
	vendor_boot 7ab10d4c22169541de129292b6823e8e80613d0fb6116e84a4ddd52fc256defb
	dtbo 3aec391b717baaf34c48dec4152ebe546b1cedd01d735eaecaf657f85252009c
	vbmeta 6f109375ad975ea2307406bd65ac9938cf4fe6722515960b9c982dd3e0fb4871
	recovery 50bd3c58ca4e42bd336b37a7b6fe6c8f83e86fe7264b14cbf43bc7e80df70f12
	EOF
fi

if [ "$WHAT" = all ] || [ "$WHAT" = kernel ]; then
	# The stock kernel's commit, and the module sources its vendor modules came from
	git_at https://github.com/LineageOS/android_kernel_oneplus_sm8650.git \
		"$T/kernel/sm8650" 3127ab97bcbbd4a86f7326b48fc3a1fbe6a4c12c
	git_at https://github.com/LineageOS/android_kernel_oneplus_sm8650-modules.git \
		"$T/kernel/sm8650-modules" 9c789e62f8f7f76754ff9db257ab08c4e212a6cc
	# Our patches on a branch of their own (kernel/patches/: UBports' Halium commits and fixes)
	K=$T/kernel/sm8650
	if ! git -C "$K" rev-parse -q --verify giuliac-halium >/dev/null; then
		git -C "$K" checkout -q -b giuliac-halium 3127ab97bcbbd4a86f7326b48fc3a1fbe6a4c12c
		git -C "$K" -c user.name=fetch-inputs -c user.email=fetch-inputs@localhost \
			am -q --committer-date-is-author-date "$ROOT"/kernel/patches/*.patch
		echo "patched kernel/sm8650: $(ls "$ROOT"/kernel/patches/*.patch | wc -l) patches"
	else
		echo "ok     kernel/sm8650 branch giuliac-halium (delete it to re-apply kernel/patches/)"
	fi
fi

if [ "$WHAT" = all ] || [ "$WHAT" = toolchain ]; then
	# AOSP clang r563880c (the stock kernel's compiler). Gitiles makes the tarball on the fly,
	# so its checksum is not stable: the extracted clang binary is checked instead.
	C=$T/toolchain/clang-r563880c
	if [ ! -x "$C/bin/clang-21" ]; then
		mkdir -p "$C"
		curl -sL --fail --retry 3 'https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/android16-qpr2-release/clang-r563880c.tar.gz' |
			tar -xzf - -C "$C"
	fi
	echo "7202556a0ecae7ab00c67c1221e502692c7a46cf1531262fc62f597820078eef  $C/bin/clang-21" |
		sha256sum -c --status && echo "ok     toolchain/clang-r563880c" ||
		{ echo "clang-r563880c: unexpected clang-21 binary" >&2; exit 1; }
fi

if [ "$WHAT" = all ] || [ "$WHAT" = rootfs ]; then
	# UBports CI builds (CI deletes old builds: keep the archived copies)
	J=https://ci.ubports.com/job
	fetch "$J/ubuntu-touch-rootfs/job/ubports%252F24.04-2.x/172/artifact/ubuntu-touch-android9plus-rootfs-arm64.tar.gz" \
		"$T/rootfs/ubuntu-touch-android9plus-rootfs-arm64.tar.gz" \
		fd8792d5f4cc03c0a4e449f4dcdabb4fcbdcb7b7a5d30f36dae2fe640b40c97a
	fetch "$J/UBportsCommunityPortsJenkinsCI/job/ubports%252Fporting%252Fcommunity-ports%252Fjenkins-ci%252Fgeneric_arm64/job/halium-16.0/144/artifact/halium_halium_arm64.tar.xz" \
		"$T/rootfs/halium_halium_arm64.tar.xz" \
		d2d93e08948b7d795211b838bb99df2f7b6ff5649f28662a8c98ca7ad95f4c36
	# The Halium initramfs ("dynparts" is a moving release: pinned by checksum)
	fetch https://github.com/halium/initramfs-tools-halium/releases/download/dynparts/initrd.img-touch-arm64 \
		"$T/halium/initrd.img-touch-arm64" \
		da1073d025e3ffca88b70463841509260e364771ce0733ed76a0b6eaf7eedc8e
	# libhybris that loads Android 16 libraries (TLSDESC), from the 26.04-1.x archive, with the
	# Pixel 6a port's checksums (ubuntu-touch-bluejay build.sh)
	V=0.1.0+git20260624+7079712-0ubports1+0~20260918102841.32+ubports26.04.1~1.gbpf11074
	while read -r sum pkg; do
		fetch "https://repo.ubports.com/pool/main/libh/libhybris/${pkg}_${V}_arm64.deb" \
			"$T/libhybris-26.04/${pkg}_${V}_arm64.deb" "$sum"
	done <<-EOF
	0c13e4cb49474c8c8e2dd70cdfaa6e8befeb61b2e1abb58c81e440222f131b77 libandroid-properties1
	1e8f65a372fec8e0e62be3b36487ba9bbbb1abd9ab319fc0be6afa236b9381a5 libhybris
	b19be62dd32c3f0761d9f1bc0e3427d51a0e574a8c5e8b3214edc302a0f1f8ee libhybris-common1
	6572538bbdaa742a1b7cd91439f5ab68616ebbff2bd7cc554e99de52e85b6ae0 libhybris-test
	a6b2166fb9b8b9b98c4cc8747cb1e3962612bd3ba69fc20cd26cc60b56103ba2 libhybris-utils
	382b7cb3dc3a24d0343a7d4bb0f3d3b2677c2d8f8992502dd9ce5a2d88fbace8 libhardware2
	e3df1a6ed1c69e4777c7cd725bafc5c08c5fdca73fe54fcd7ba6c0f4837c822b libmedia1
	50237b5e68d309358adba39adc79e386747ea4094a0c309d785199ae89f04348 libvulkan1-hybris
	EOF
	# UBports' shared GKI files, and the Pixel 9 port's vndservicemanager without SELinux checks
	git_at https://gitlab.com/ubports/porting/community-ports/android12/generic/halium-gki.git \
		"$T/reference/halium-gki" e05c1ebd0aab755747e6a0702ced130baeb42904
	git_at https://gitlab.com/ubports/porting/community-ports/android16/google-pixel-9/google-zumapro.git \
		"$T/reference/zumapro" 02787eaf5425c3b276effca2274a10ed83ad75b6
fi
