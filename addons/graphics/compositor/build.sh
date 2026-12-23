#!/bin/bash
# The graphics addon's compositor part: rebuilt copies of Ubuntu Touch's own display libraries, with the
# fixes in patches/. Each copy is made from the commit of the package it stands in for, against UBports'
# libraries, and is used on a phone only if the phone has exactly that package's file.
# releases/*.lock say which packages and files (release.sh writes one from a root filesystem).
#
# Usage: addons/graphics/compositor/build.sh OUT [COMPONENT...]
#   NOPATCH=1   without our fixes, to compare with the packages' files. Not for a phone
#   OUT/files/<SHA-256 of the file it replaces>   the copies
#   OUT/sets/<component>.<commit>                 per component: that sum, the copy's sum, the path.
#                                                 All of a set are used, or none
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
fix() { # component folder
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

build() { # component commit lock
	local c=$1 commit=$2 lock=$3 w=$WORK/$1.$2 image=ut-graphics-$1 stock path f
	[ ! -e "$w" ] || rm -rf "$w"
	mkdir -p "$w"
	cp "$HERE/docker/aarch64.cmake" "$w/"
	if [ "$c" = mir1 ]; then
		# UBports packages the tarball; its "+dfsg" only drops test files
		local tar=$CACHE/mir-1.8.3.tar.gz p gen=$w/src/src/wayland/generated/CMakeLists.txt
		[ -f "$tar" ] || curl -fsSL --retry 3 -o "$tar" "$MIR_URL"
		echo "$MIR_SHA  $tar" | sha256sum -c --quiet
		mkdir "$w/src"; tar -xzf "$tar" -C "$w/src" --strip-components=1
		fetch mir1 "$commit" "$w/pkg"
		grep -v -e '^#' -e '^[[:space:]]*$' "$w/pkg/debian/patches/series" | while read -r p; do
			patch -d "$w/src" -p1 -s --fuzz=0 <"$w/pkg/debian/patches/$p"
		done
		fix mir1 "$w/src"
		# Its Wayland generator, built for arm64, cannot run here: UBports' amd64 build of it, in the image
		grep -q '${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator' "$gen"
		sed -i -e 's|${CMAKE_BINARY_DIR}/bin/mir1_wayland_generator|/usr/bin/mir1_wayland_generator|g' \
			-e '/^[[:space:]]*DEPENDS mir1_wayland_generator[[:space:]]*$/d' "$gen"
	else
		fetch "$c" "$commit" "$w/src"
		fix "$c" "$w/src"
	fi
	docker build -q -t "$image" "$HERE/docker/$c" >/dev/null
	docker run --rm --network none -u "$(id -u):$(id -g)" -v "$w:/w" "$image" bash -c "$FLAGS${RUN[$c]}"
	: >"$w/set"
	while read -r _ _ stock path; do
		f=$w/result/$(result_of "$path")
		install -m 644 "$f" "$OUT/files/$stock"
		echo "$stock $(sha256sum <"$f" | cut -c1-64) $path" >>"$w/set"
	done < <(grep "^file $c " "$lock")
	[ -s "$w/set" ]
	cp "$w/set" "$OUT/sets/$c.$commit"
	echo "$c $commit: built"
}

pids=()
for lock in "$HERE"/releases/*.lock; do
	while read -r _ c commit _; do
		[ $# = 0 ] || [[ " $* " == *" $c "* ]] || continue
		[[ " ${seen:-} " == *" $c.$commit "* ]] && continue # the same package in two releases
		seen="${seen:-} $c.$commit"
		build "$c" "$commit" "$lock" & pids+=($!)
	done < <(grep '^source ' "$lock")
done
bad=0; for p in "${pids[@]}"; do wait "$p" || bad=1; done
[ $bad = 0 ] || { echo "not all were built" >&2; exit 1; }
