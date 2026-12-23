#!/bin/bash
# The graphics addon's compositor part: rebuilt copies of Ubuntu Touch's own display libraries, with the
# fixes in patches/. Each copy is made from the commit of the package it stands in for, against UBports'
# libraries, and is used on a phone only if the phone has exactly that package's file.
# releases/*.lock say which packages and files (release.sh writes one from a root filesystem).
#
# Usage: addons/graphics/compositor/build.sh OUT [COMPONENT...]
#   NOPATCH=1   without our fixes, to compare with the packages' files. Not for a phone
#   OUT/files/<SHA-256>             the copies
#   OUT/sets/<component>.<commit>   per component: the sum of the file it replaces, the copy's sum, the
#                                   path. All of a set are used, or none
#   OUT/licenses/                   Xwayland's; the others' are Debian's common ones
#   OUT/sets/x11.<release>          X11 programs on the GPU: Xwayland, Lomiri's side of it and a second build
#                                   of mir1 and qtmir, with patches/x11/ instead. Used in place of those two
# COMPONENT: the names in REPO and TEXT below; x11/NAME for one of the X11 group.
# From stone-ut's tools/{mir1,qtmir,mir-android2-platform,qtubuntu}/build.sh. In Docker, no root.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
mkdir -p "${1:?usage: build.sh OUT [COMPONENT...]}"
OUT=$(cd "$1" && pwd); shift
WORK=$ROOT/out/ut-graphics-addon/compositor${NOPATCH:+-nopatch}
CACHE=$ROOT/out/ut-graphics-addon/cache
UBPORTS=https://gitlab.com/ubports/development/core
declare -A REPO=(
	[mir1]=$UBPORTS/packaging/mir1.git
	[qtmir]=$UBPORTS/qtmir.git
	[mir-android2-platform]=$UBPORTS/hybris-support/mir-android2-platform.git
	[qtubuntu]=$UBPORTS/qtubuntu.git
)
# Not libraries but text: a page of System Settings, with the refresh rate slider; Lomiri's shell and its
# start script for Xwayland; Qt WebEngine's settings. Each file as the package has it, checked by its sum
declare -A TEXT=(
	[/usr/share/lomiri-system-settings/qml-plugins/brightness/PageComponent.qml]="lomiri-system-settings plugins/brightness/PageComponent.qml"
	[/usr/share/lomiri/Shell.qml]="lomiri qml/Shell.qml"
	[/usr/libexec/Xwayland.lomiri]="lomiri data/systemd-user/Xwayland.lomiri.in"
	[/etc/profile.d/qtwebengine-gpu.sh]="hybris-support/lxc-android-config etc/profile.d/qtwebengine-gpu.sh"
)
COMMON="mir-android2-platform mir1 qtmir qtubuntu lomiri-system-settings"
X11="mir1 qtmir xwayland lomiri lxc-android-config"
XWAYLAND_URL=https://launchpad.net/ubuntu/+archive/primary/+sourcefiles/xwayland/2:23.2.6-1ubuntu0.8
XWAYLAND_SHA=1c9a366b4e7ccadba0f9bd313c59eae12d23bd72543b22a26eaf8b20835cfc6d
XWAYLAND_DEBIAN_SHA=00c7667cf0109ee79c60b196d63db7ecc8baf45ed1d65263d85fc122bd699aba
MIR_URL=https://github.com/canonical/mir/archive/refs/tags/v1.8.3.tar.gz
MIR_SHA=47409843564623389bd3c84fbd9f919d07b62c3f06844d3abaef83b20e661ba1
mkdir -p "$CACHE" "$WORK" "$OUT/files" "$OUT/sets"

fetch() { # component commit folder
	local git=$CACHE/$1.git try
	exec 9>"$CACHE/$1.lock"; flock 9 # two builds at once share the cache
	for try in 1 2 3; do
		git -C "$git" cat-file -e "$2^{commit}" 2>/dev/null && break
		if [ -d "$git" ]; then git -C "$git" fetch -q origin '+refs/heads/*:refs/heads/*' || sleep 5
		else git clone -q --bare "${REPO[$1]}" "$git" || sleep 5; fi
	done
	flock -u 9
	git clone -q --shared --no-checkout "$git" "$3"
	git -C "$3" checkout -q "$2"
}
get() { # file URL SHA-256: into the cache
	[ -f "$CACHE/$1" ] || { curl -fsSL --retry 3 -o "$CACHE/$1.$$" "$2"; mv "$CACHE/$1.$$" "$CACHE/$1"; }
	echo "$3  $CACHE/$1" | sha256sum -c --quiet
}
series() { # folder with debian/ in it, folder to change
	local p
	grep -v -e '^#' -e '^[[:space:]]*$' "$1/debian/patches/series" | while read -r p; do
		patch -d "$2" -p1 -s --fuzz=0 <"$1/debian/patches/$p"
	done
}
fix() { # [x11/]component folder
	[ -z "${NOPATCH:-}" ] || return 0
	local p
	for p in "$HERE/patches/$1"/*.patch; do patch -d "$2" -p1 -s --fuzz=0 --no-backup-if-mismatch <"$p"; done
}

# What runs in the containers. /w/src: the source, /w/build: empty, results to /w/result/
FLAGS='set -e; mkdir -p /w/build /w/result
	export DEB_BUILD_MAINT_OPTIONS=hardening=+all
	eval "$(dpkg-architecture -aarm64 -c dpkg-buildflags --export=sh 2>/dev/null)"
	export CFLAGS="$CFLAGS $CPPFLAGS" CXXFLAGS="$CXXFLAGS $CPPFLAGS"
	run() { "$@" >>/w/log 2>&1 || { grep -m 20 -B2 -A8 "error" /w/log || tail -40 /w/log; exit 1; }; }
	setup() { run cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
		-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
		-DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config "$@"; }
	strip() { aarch64-linux-gnu-strip "$@"; }
	cd /w/build
'
declare -A RUN=(
	[mir1]='setup -DCMAKE_INSTALL_LIBEXECDIR=lib/aarch64-linux-gnu/mir -DMIR_BUILD_INTERPROCESS_TESTS=OFF \
			-DMIR_FATAL_COMPILE_WARNINGS=OFF -DMIR_ENABLE_WLCS_TESTS=OFF -DMIR_EGL_SUPPORTED=ON \
			-DMIR_LINK_TIME_OPTIMIZATION=ON -DMIR_USE_LD=ld -DMIR_ENABLE_TESTS=OFF "-DMIR_PLATFORM=mesa-kms;mesa-x11;wayland"
		run make -j16 mir1server
		strip --remove-section=.comment --remove-section=.note --strip-unneeded -o /w/result/libmir1server.so.53 \
			"$(find . -name libmir1server.so.53 | head -n 1)"'
	[qtmir]='setup -DWITH_CONTENTHUB=ON -DWerror=ON -DNO_TESTS=ON
		run make -j16 qtmirapplicationplugin qtmirserver
		strip --strip-unneeded -o /w/result/libqtmirapplicationplugin.so src/modules/QtMir/Application/libqtmirapplicationplugin.so
		strip --strip-unneeded -o /w/result/libqt5mir1server.so.1 "$(readlink -f "$(find . -name libqt5mir1server.so.1 | head -n 1)")"'
	[mir-android2-platform]='setup -DMIR_ENABLE_TESTS=OFF
		run make -j16 mirplatformgraphicsandroid
		strip --strip-unneeded -o /w/result/graphics-android2.so.16 "$(find . -name "graphics-android2.so.*" -type f | head -n 1)"'
	# In the source folder, as debhelper does: assert messages have the paths. The cross file takes Debian's
	# flags, without the ones added above
	[xwayland]='export DEB_BUILD_MAINT_OPTIONS=hardening=+all
		eval "$(dpkg-architecture -aarm64 -c dpkg-buildflags --export=sh 2>/dev/null)"
		mkdir /w/src/obj-aarch64-linux-gnu; cd /w/src/obj-aarch64-linux-gnu
		meson env2mfile --cross --debarch arm64 -o cross.ini 2>/dev/null
		unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS
		run meson setup --cross-file cross.ini --wrap-mode=nodownload --buildtype=plain --prefix=/usr \
			--sysconfdir=/etc --localstatedir=/var --libdir=lib/aarch64-linux-gnu -Dbuilder_addr=debian-x@lists.debian.org . ..
		run ninja -j16 hw/xwayland/Xwayland
		strip --remove-section=.comment --remove-section=.note --strip-unneeded -o /w/result/Xwayland hw/xwayland/Xwayland'
	# As its debian/rules: Qt 5 with qmake and its own flags; Qt 6 with CMake and Debian'"'"'s, taken in the
	# source folder, whose path is then recorded as "."
	[qtubuntu]='(unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS DEB_BUILD_MAINT_OPTIONS
		run aarch64-linux-gnu-qmake "QMAKE_CXXFLAGS=-DPLATFORM_API_TOUCH" /w/src/qtubuntu.pro
		run make -j16)
		strip -o /w/result/qt5 src/ubuntumirclient/libqpa-ubuntumirclient.so
		cd /w/src
		export DEB_HOST_ARCH=arm64
		for f in CFLAGS CXXFLAGS CPPFLAGS LDFLAGS; do export "$f=$(dpkg-buildflags --get $f 2>/dev/null)"; done
		mkdir -p /w/build-qt6; cd /w/build-qt6
		run cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None -DCMAKE_INSTALL_PREFIX=/usr \
			-DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu -DQT_HOST_PATH=/usr \
			-DQT_HOST_PATH_CMAKE_DIR=/usr/lib/x86_64-linux-gnu/cmake -DPLATFORM_API_TOUCH=ON
		run make -j16
		strip -o /w/result/qt6 "$(find . -name libqpa-ubuntumirclient.so -type f | head -n 1)"'
)
result_of() { # path on the phone -> the file in result/
	case $1 in */qt5/plugins/platforms/*) echo qt5 ;; */qt6/plugins/platforms/*) echo qt6 ;; *) basename "$1" ;; esac
}

build() { # [x11/]component commit lock
	local v=$1 c=${1#x11/} commit=$2 lock=$3 w=$WORK/${1/\//-}.$2 stock path f new
	[ ! -e "$w" ] || rm -rf "$w"
	mkdir -p "$w"
	cp "$HERE/docker/aarch64.cmake" "$w/"
	case $c in
	mir1)
		# UBports packages the tarball; its "+dfsg" only drops test files
		local gen=$w/src/src/wayland/generated/CMakeLists.txt
		mkdir "$w/src"; tar -xzf "$CACHE/mir-1.8.3.tar.gz" -C "$w/src" --strip-components=1
		fetch mir1 "$commit" "$w/pkg"
		series "$w/pkg" "$w/src"
		fix "$v" "$w/src"
		# Its Wayland generator, built for arm64, cannot run here: UBports' amd64 build of it, in the image
		grep -q '${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator' "$gen"
		sed -i -e 's|${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator|/usr/bin/mir1_wayland_generator|g' \
			-e '/^[[:space:]]*DEPENDS mir1_wayland_generator[[:space:]]*$/d' "$gen" ;;
	xwayland) # Ubuntu's own package
		[ "$commit" = 23.2.6-1ubuntu0.8 ] || { echo "xwayland $commit: another version than the sums here are of" >&2; return 1; }
		mkdir "$w/src"; tar -xJf "$CACHE/xwayland_23.2.6.orig.tar.xz" -C "$w/src" --strip-components=1
		tar -xJf "$CACHE/xwayland_$commit.debian.tar.xz" -C "$w/src"
		series "$w/src" "$w/src"
		fix "$v" "$w/src"
		mkdir -p "$OUT/licenses"
		{ cat "$w/src/COPYING"; echo; echo "hw/xwayland/wayland-android.xml, from libhybris:"
			sed -n '/<copyright>/,/<\/copyright>/{/copyright>/!p}' "$w/src/hw/xwayland/wayland-android.xml" 2>/dev/null || true
		} >"$OUT/licenses/xwayland.copyright" ;;
	lomiri | lomiri-system-settings | lxc-android-config)
		while read -r _ _ stock path; do
			f=$w/result$path
			mkdir -p "$(dirname "$f")"
			curl -fsSL --retry 3 "$UBPORTS/${TEXT[$path]% *}/-/raw/$commit/${TEXT[$path]#* }" | sed 's|@XWAYLAND_BIN@|/usr/bin/Xwayland|' >"$f"
			echo "$stock  $f" | sha256sum -c --quiet
		done < <(grep "^file $c " "$lock")
		fix "$v" "$w/result" ;;
	*)
		fetch "$c" "$commit" "$w/src"
		fix "$v" "$w/src" ;;
	esac
	if [ -d "$HERE/docker/$c" ]; then
		docker build -q -t "ut-graphics-$c" "$HERE/docker/$c" >/dev/null
		docker run --rm --network none -u "$(id -u):$(id -g)" -v "$w:/w" "ut-graphics-$c" bash -c "$FLAGS${RUN[$c]}"
	fi
	: >"$w/set"
	while read -r _ _ stock path; do
		f=$w/result$path
		[ -f "$f" ] || f=$w/result/$(result_of "$path")
		new=$(sha256sum <"$f" | cut -c1-64)
		install -m 644 "$f" "$OUT/files/$new"
		echo "$stock $new $path" >>"$w/set"
	done < <(grep "^file $c " "$lock")
	[ -s "$w/set" ]
	[ "$v" != "$c" ] || cp "$w/set" "$OUT/sets/$c.$commit"
	echo "$v $commit: built"
}

get mir-1.8.3.tar.gz "$MIR_URL" "$MIR_SHA"
get xwayland_23.2.6.orig.tar.xz "$XWAYLAND_URL/xwayland_23.2.6.orig.tar.xz" "$XWAYLAND_SHA"
get xwayland_23.2.6-1ubuntu0.8.debian.tar.xz "$XWAYLAND_URL/xwayland_23.2.6-1ubuntu0.8.debian.tar.xz" "$XWAYLAND_DEBIAN_SHA"
all=$COMMON; for c in $X11; do all="$all x11/$c"; done
pids=()
for lock in "$HERE"/releases/*.lock; do
	for c in $all; do
		[ $# = 0 ] || [[ " $* " == *" $c "* ]] || continue
		commit=$(awk -v c="${c#x11/}" '$1 == "source" && $2 == c { print $3 }' "$lock")
		[ -n "$commit" ] || { echo "$lock has no ${c#x11/}" >&2; exit 1; }
		[[ " ${seen:-} " == *" $c.$commit "* ]] && continue # the same package in two releases
		seen="${seen:-} $c.$commit"
		build "$c" "$commit" "$lock" & pids+=($!)
	done
done
bad=0; for p in "${pids[@]}"; do wait "$p" || bad=1; done
[ $bad = 0 ] || { echo "not all were built" >&2; exit 1; }
# The X11 group of each release, once all of it is there
for lock in "$HERE"/releases/*.lock; do
	files=()
	for c in $X11; do files+=("$WORK/x11-$c.$(awk -v c="$c" '$1 == "source" && $2 == c { print $3 }' "$lock")/set"); done
	name=$(basename "$lock" .lock)
	if cat "${files[@]}" >"$WORK/x11.$name" 2>/dev/null; then cp "$WORK/x11.$name" "$OUT/sets/"; else echo "x11.$name: not complete yet" >&2; fi
done
