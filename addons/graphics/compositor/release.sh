#!/bin/bash
# Which packages an Ubuntu Touch release has, for build.sh: writes releases/NAME.lock from the release's
# root filesystem, unpacked. Run it for each new release, then build.sh; what did not change is
# built from the same source again.
#
# Usage: addons/graphics/compositor/release.sh NAME ROOTFS
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NAME=${1:?usage: release.sh NAME ROOTFS} R=${2:?usage: release.sh NAME ROOTFS}
L=usr/lib/aarch64-linux-gnu
version() { awk -v p="Package: $1" '$0 == p { f = 1 } f && /^Version: / { print $2; exit }' "$R/var/lib/dpkg/status"; }
one() { # component package file...
	local c=$1 v commit f; v=$(version "$2"); shift 2
	# ...~1.gbp59ab05 or ...~72f96d2+ubports24.04.2: UBports' builds name their commit
	commit=$(sed -n -e 's/.*\.gbp\([0-9a-f]\{6,\}\)$/\1/p' -e 's/.*~\([0-9a-f]\{7,\}\)+ubports[0-9.]*$/\1/p' <<<"$v")
	[ "$c" != xwayland ] || commit=${v#*:} # Ubuntu's: the version is the source
	[ -n "$commit" ] || { echo "$c: no commit in the version $v" >&2; exit 1; }
	echo "source $c $commit $v"
	for f; do echo "file $c $(sha256sum <"$R/$f" | cut -c1-64) /$f"; done
}
{
	echo "# $NAME, written by release.sh: 'source COMPONENT COMMIT VERSION', 'file COMPONENT SHA-256 PATH'"
	one mir-android2-platform mir1-platform-graphics-android2-16 $L/mir1/server-platform/graphics-android2.so.16
	one mir1 libmir1server53 $L/libmir1server.so.53
	one qtmir libqt5mir1server1 $L/qt5/qml/QtMir.0.1/Application/libqtmirapplicationplugin.so $L/libqt5mir1server.so.1
	one lomiri-system-settings lomiri-system-settings usr/share/lomiri-system-settings/qml-plugins/brightness/PageComponent.qml
	one qtubuntu qtubuntu-android $L/qt5/plugins/platforms/libqpa-ubuntumirclient.so $L/qt6/plugins/platforms/libqpa-ubuntumirclient.so
	one xwayland xwayland usr/bin/Xwayland
	one lomiri lomiri usr/share/lomiri/Shell.qml usr/libexec/Xwayland.lomiri
	one lxc-android-config lxc-android-config etc/profile.d/qtwebengine-gpu.sh
} >"$HERE/releases/$NAME.lock.new"
mv "$HERE/releases/$NAME.lock.new" "$HERE/releases/$NAME.lock"
cat "$HERE/releases/$NAME.lock"
