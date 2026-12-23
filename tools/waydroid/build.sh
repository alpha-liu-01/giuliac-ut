#!/bin/bash
# Builds Waydroid's Android 16 images (system.img and vendor.img, LineageOS 23.2) for Halium phones,
# this one and others (docs/stage8-waydroid.md, W3; docs/stage9-addons.md, W3): Waydroid's own
# dev/lineage-23.2 tree, whose base-patches-36 already pass the host's gralloc allocator and camera
# provider through /dev/host_binder and read their callbacks; without Mesa, so Waydroid's Android
# uses the vendor's Adreno driver from the host's /vendor; without Google's apps or Widevine, which
# are not even fetched (local_manifests/03-giuliac-no-google.xml). Runs on the build computer, no
# container (the host builds LineageOS 23.2 as it is).
#
# No phone's hardware is built in: addons/android/autoconfig/waydroid-autoconfig finds it on the
# phone and writes it into Waydroid's overlay. Until build 19 this phone had an image of its own.
#
#   WAYDROID_TREE=/path/to/tree bash tools/waydroid/build.sh setup   local manifests (Waydroid's at
#                                                                    $WAYDROID_VENDOR_REV, then ours)
#   WAYDROID_TREE=... bash tools/waydroid/build.sh sync              repo sync
#   WAYDROID_TREE=... bash tools/waydroid/build.sh build             patches once, then the images,
#                                                                    copied to out/waydroid-images/
#
#   WAYDROID_DEVICE=waydroid_arm64 WAYDROID_TREE=... bash tools/waydroid/build.sh build
#                                                                    with 32-bit apps, for phones whose
#                                                                    processor runs them, to
#                                                                    out/waydroid-images-waydroid_arm64/
#   WAYDROID_IMAGES=/a/folder                                        copy the images there instead
#   WAYDROID_KEYS=/a/private/folder                                  sign with these keys
#                                                                    (tools/waydroid/make-keys.sh);
#                                                                    default ~/.android-certs/waydroid
#
# The tree is a LineageOS 23.2 repo checkout (repo init -u https://github.com/LineageOS/android.git
# -b lineage-23.2 --depth=1); the first one here was a copy-on-write copy of another LineageOS 23.2
# checkout, so nothing was downloaded twice.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=${WAYDROID_TREE:?set WAYDROID_TREE to the LineageOS 23.2 tree}
# Waydroid's vendor tree, branch dev/lineage-23.2, pinned (its manifest fragments and patches)
WAYDROID_VENDOR_REV=${WAYDROID_VENDOR_REV:-d671dd122a8ee421c0cf1acd56704411e9326cb6}
RAW=https://raw.githubusercontent.com/waydroid/android_vendor_waydroid/$WAYDROID_VENDOR_REV
JOBS=${JOBS:-$(nproc)}
# The phone's Oryon cores have no AArch32 (32-bit ARM): the 64-bit only product, or Android's init
# shuts down at the first 32-bit program (docs/stage8-waydroid.md, W1)
DEVICE=${WAYDROID_DEVICE:-waydroid_arm64_only}
cd "$T"
[ -d .repo ] || { echo "$T is not a repo checkout" >&2; exit 1; }

case "${1:-}" in
setup)
	mkdir -p .repo/local_manifests
	for f in 00-remotes.xml 01-removes.xml 02-waydroid.xml; do
		curl -fsSL "$RAW/manifest_scripts/manifests-36/$f" -o ".repo/local_manifests/$f"
	done
	cp "$ROOT/tools/waydroid/local_manifests/"*.xml .repo/local_manifests/
	ls .repo/local_manifests
	;;
sync)
	# GitHub throttles many parallel fetches: few jobs, retries
	repo sync -c --no-tags --no-clone-bundle --force-sync -d -j"${SYNC_JOBS:-8}" --retry-fetches=5
	# vendor/extra is Waydroid's vendor tree; the patches below must be the pinned ones
	[ "$(git -C vendor/extra rev-parse HEAD)" = "$WAYDROID_VENDOR_REV" ] ||
		echo "note: vendor/extra is at $(git -C vendor/extra rev-parse --short HEAD), not ${WAYDROID_VENDOR_REV:0:12}" >&2
	;;
build)
	set +u; source build/envsetup.sh; set -u
	# Waydroid's patches once, on a clean tree: running them again re-applies some and conflicts
	# on others
	if [ ! -f .waydroid-patches-applied ]; then
		# Waydroid's patches that no longer apply to the current LineageOS 23.2, rebased, in
		# place of theirs (tools/waydroid/patches/: system/core 0020, after the 2026-12
		# security update's seals check in is_memfd_fd)
		cp -v -r "$ROOT/tools/waydroid/patches/base-patches-36/." vendor/extra/waydroid-patches/base-patches-36/
		set +u; apply-waydroid-patches; set -u
		git -C vendor/extra rev-parse HEAD >.waydroid-patches-applied
	fi
	# Our own patches on top, from tools/waydroid/patches/<set>/<project path with / as _>/, each
	# once (.<set>-patches-applied/ records them): giuliac/, made for Ubuntu Touch on this phone,
	# then generic/, from stone-droidian, for phones with older vendors (HIDL HALs, 5.4 kernels)
	for set in giuliac generic; do
		mkdir -p ".$set-patches-applied"
		for dir in "$ROOT/tools/waydroid/patches/$set"/*/; do
			proj=$(basename "$dir" | tr _ /)
			for p in "$dir"*.patch; do
				mark=".$set-patches-applied/$(basename "$dir")-$(basename "$p")"
				[ -f "$mark" ] && continue
				echo "$set: $(basename "$p") on $proj"
				git -C "$proj" am -q "$p"
				touch "$mark"
			done
		done
	done
	export TARGET_USE_MESA=false ANDROID_USE_GAPPS=false ANDROID_USE_WIDEVINE=false
	# The images are published: not the build computer's user and host name in ro.build.user,
	# ro.build.host and the build number
	export BUILD_USERNAME=${BUILD_USERNAME:-giuliac} BUILD_HOSTNAME=${BUILD_HOSTNAME:-localhost}
	# The host's waydroid-autoconfig sets the image up (patches/generic/device_waydroid_waydroid/0004):
	# none of the switches that build one phone's HALs in, whatever the environment has
	export WAYDROID_AUTOCONFIG=true
	export WAYDROID_HOST_QTI_GRALLOC4=false WAYDROID_HOST_AIDL_HALS="" WAYDROID_HOST_HIDL_HALS=""
	export WAYDROID_HOST_QTI_C2=false WAYDROID_HOST_GNSS_BRIDGE=false WAYDROID_HOST_HIDL_NO_GNSS=true
	# Bluetooth and NFC are Ubuntu Touch's (BlueZ, nfcd): no Bluetooth or NFC feature in Android,
	# no Bluetooth HAL (patches/giuliac/device_waydroid_waydroid/0002)
	export WAYDROID_NO_BLUETOOTH=${WAYDROID_NO_BLUETOOTH:-true}
	export WAYDROID_NO_NFC=${WAYDROID_NO_NFC:-true}
	# Lomiri's volume is the only one: Android's is fixed at full level, and its streams have the
	# role the sound indicator controls for media (patches/giuliac/device_waydroid_waydroid/0003,
	# hardware_waydroid/0001)
	export WAYDROID_FIXED_VOLUME=${WAYDROID_FIXED_VOLUME:-true}
	export WAYDROID_PULSE_MEDIA_ROLE=${WAYDROID_PULSE_MEDIA_ROLE-multimedia}
	# Lomiri cuts icons into its own shape: whole squares, not Android's circles
	# (patches/giuliac/lineage-sdk/0002, device_waydroid_waydroid/0008)
	export WAYDROID_SQUARE_ICONS=${WAYDROID_SQUARE_ICONS:-true}
	# A late buffer must not replace the PulseAudio stream (patches/giuliac/device_waydroid_waydroid/0004)
	export WAYDROID_PULSE_IGNORE_UNDERRUN=${WAYDROID_PULSE_IGNORE_UNDERRUN:-true}
	# Our own signing keys, or everything is signed with the public test keys of Android's source.
	# They are in the tree only during the build (a link won't do: the build doesn't follow it)
	KEYS=${WAYDROID_KEYS:-$HOME/.android-certs/waydroid}
	PRIV=$T/vendor/lineage-priv/keys
	if [ -d vendor/lineage-priv ] && [ ! -f vendor/lineage-priv/.from-giuliac-ut ]; then
		echo "vendor/lineage-priv is not from this script; move it away first" >&2
		exit 1
	fi
	drop_keys() { [ ! -f "$T/vendor/lineage-priv/.from-giuliac-ut" ] || rm -rf "$T/vendor/lineage-priv"; }
	drop_keys
	if [ -f "$KEYS/keys.mk" ]; then
		trap drop_keys EXIT
		(umask 077; mkdir vendor/lineage-priv; touch vendor/lineage-priv/.from-giuliac-ut; cp -rp "$KEYS" "$PRIV")
		echo "signing with the keys in $KEYS"
	else
		echo "WARNING: no keys in $KEYS: signing with public test keys, not for sharing" >&2
	fi
	source vendor/lineage/vars/aosp_target_release
	target="lineage_${DEVICE}-${aosp_target_release}-userdebug"
	echo "lunch $target"
	set +u; lunch "$target"; set -u
	make systemimage vendorimage -j"$JOBS"
	if [ -f "$KEYS/keys.mk" ]; then
		python3 -I "$ROOT/tools/waydroid/check-keys.py" "$T" "$KEYS" \
			out/target/product/"$DEVICE"/system out/target/product/"$DEVICE"/vendor
	fi
	# out/waydroid-images/ is what this port publishes (make-ota.sh)
	IMAGES=$ROOT/out/waydroid-images
	[ "$DEVICE" = waydroid_arm64_only ] || IMAGES=$IMAGES-$DEVICE
	IMAGES=${WAYDROID_IMAGES:-$IMAGES}
	mkdir -p "$IMAGES"
	cp -v out/target/product/"$DEVICE"/system.img out/target/product/"$DEVICE"/vendor.img "$IMAGES/"
	(cd "$IMAGES" && sha256sum system.img vendor.img | tee SHA256SUMS)
	;;
*)
	echo "usage: WAYDROID_TREE=... bash $0 setup|sync|build" >&2
	exit 2
	;;
esac
