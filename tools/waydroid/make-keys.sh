#!/bin/bash
# Creates the private keys that sign the Waydroid images (docs/stage9-addons.md, "The images' own
# keys"). Without them the build signs everything with the test keys of Android's source, which are
# public: anyone could make an app that Android treats as part of the system.
#
#   bash tools/waydroid/make-keys.sh /a/private/folder
#
# The folder must be outside every repository; tools/waydroid/build.sh takes it as WAYDROID_KEYS.
# Existing keys are never replaced: a second run only adds what is missing. The keys have no
# password (the build signs without asking), so the folder's safety is the keys' safety. Keep a
# copy: images signed with other keys can't take over the Android data of these.
#
# Per name: NAME.pk8 (private key) and NAME.x509.pem (certificate); for Android's modules (APEX)
# also NAME.pem (the same private key, for the seal inside the module) and NAME.avbpubkey. keys.mk
# and Android.bp tell the build to use them and hold nothing secret.
set -euo pipefail
umask 077
D=${1:?usage: make-keys.sh FOLDER}
BITS=4096
SUBJECT=${WAYDROID_KEY_SUBJECT:-/O=giuliac-ut}
D=$(realpath -m "$D")
up=$D
while [ ! -d "$up" ]; do up=$(dirname "$up"); done
if git -C "$up" rev-parse --git-dir >/dev/null 2>&1; then
	echo "$D is inside a git repository; choose another folder" >&2
	exit 1
fi
mkdir -p "$D"
chmod 700 "$D"

# The general keys. testkey is made below, as a copy of releasekey (Android's SELinux rules name it)
GENERAL="releasekey platform shared media networkstack nfc bluetooth sdk_sandbox"
# Android's modules, module name = key name. com.android.apex.cts.shim is not here: an empty module
# Android accepts only as Google built it
APEX="com.android.adbd com.android.adservices com.android.appsearch com.android.art com.android.bt
com.android.configinfrastructure com.android.conscrypt com.android.crashrecovery
com.android.devicelock com.android.extservices com.android.healthfitness com.android.i18n
com.android.ipsec com.android.media com.android.media.swcodec com.android.mediaprovider
com.android.neuralnetworks com.android.nfcservices com.android.ondevicepersonalization
com.android.os.statsd com.android.permission com.android.profiling com.android.resolv
com.android.rkpd com.android.runtime com.android.scheduling com.android.sdkext
com.android.telephonycore com.android.tethering com.android.tzdata com.android.uprobestats
com.android.uwb com.android.virt com.android.vndk com.android.wifi"
# The vendor partition's modules, which share one key
VENDOR_KEY=com.android.hardware
VENDOR_APEX="com.android.hardware.security.authgraph com.android.hardware.security.secretkeeper"
# Apps inside those modules with keys of their own, app:key name
APPS="AdServicesApk:com.android.adservices.api com.android.appsearch.apk:com.android.appsearch.apk
FederatedCompute:com.android.federatedcompute
HealthConnectBackupRestore:com.android.health.connect.backuprestore
HealthConnectController:com.android.healthconnect.controller
OsuLogin:com.android.hotspot2.osulogin SafetyCenterResources:com.android.safetycenter.resources
ServiceConnectivityResources:com.android.connectivity.resources
ServiceUwbResources:com.android.uwb.resources ServiceWifiResources:com.android.wifi.resources
WifiDialog:com.android.wifi.dialog"

made=0
# key NAME [apex]: made in a folder of its own; NAME.pk8 comes last, so a key without it was never
# finished and is made again, and one with it is never touched
key() {
	if [ -f "$D/$1.pk8" ]; then
		[ -f "$D/$1.x509.pem" ] && { [ "${2:-}" != apex ] || [ -f "$D/$1.pem" ]; } && return
		echo "$D/$1.pk8 is there, but not the files that belong to it: restore them from your copy" >&2
		return 1
	fi
	local t="$D/.new-$1"
	mkdir -p "$t"
	openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:$BITS -out "$t/$1.pem"
	openssl req -new -x509 -sha256 -key "$t/$1.pem" -out "$t/$1.x509.pem" -days 10000 \
		-subj "$SUBJECT/CN=$1"
	openssl pkcs8 -in "$t/$1.pem" -topk8 -outform DER -out "$t/$1.pk8" -nocrypt
	if [ "${2:-}" = apex ]; then
		python3 -I "$(dirname "$0")/avb-pubkey.py" "$t/$1.pem" "$t/$1.avbpubkey"
		mv -f "$t/$1.pem" "$t/$1.avbpubkey" "$D/"
		# this one module's public key has another file ending in Android's source
		[ "$1" != com.android.vndk ] || cp "$D/$1.avbpubkey" "$D/$1.pubkey"
	else
		rm "$t/$1.pem"
	fi
	mv -f "$t/$1.x509.pem" "$D/"
	mv -n "$t/$1.pk8" "$D/"
	rmdir "$t"
}
for k in $GENERAL; do key "$k" & made=$((made + 1)); done
for k in $APEX $VENDOR_KEY; do key "$k" apex & made=$((made + 1)); done
for a in $APPS; do key "${a#*:}" & made=$((made + 1)); done
for ((i = 0; i < made; i++)); do wait -n; done
for e in pk8 x509.pem; do [ -f "$D/testkey.$e" ] || cp "$D/releasekey.$e" "$D/testkey.$e"; done

K=vendor/lineage-priv/keys
{
	echo "# Made by giuliac-ut tools/waydroid/make-keys.sh"
	echo "PRODUCT_DEFAULT_DEV_CERTIFICATE := $K/releasekey"
	# Bluetooth's SELinux certificate is the public one unless named
	echo "PRODUCT_MAINLINE_BLUETOOTH_SEPOLICY_DEV_CERTIFICATES := $K"
	echo "PRODUCT_CERTIFICATE_OVERRIDES := \\"
	for k in $APEX; do echo "    $k:$k.certificate.own \\"; done
	for k in $VENDOR_APEX; do echo "    $k:$VENDOR_KEY.certificate.own \\"; done
	for a in $APPS; do echo "    $a.certificate.own \\"; done
	echo
} >"$D/keys.mk"
{
	echo "// Made by giuliac-ut tools/waydroid/make-keys.sh"
	for k in $APEX $VENDOR_KEY $APPS; do
		k=${k#*:}
		printf 'android_app_certificate {\n    name: "%s.certificate.own",\n    certificate: "%s",\n}\n' "$k" "$k"
	done
} >"$D/Android.bp"
chmod 600 "$D"/*
echo "$D: $(ls "$D" | grep -c '\.pk8$') keys. Keep a safe copy of this folder, and never publish it."
