#!/bin/bash
# Compares a build with the files it stands in for: the exported symbols, the libraries it needs, its name.
# Nothing may be missing, or programs built against the package would not find what they look for. What a
# fix adds is listed.
#
# Usage: addons/graphics/compositor/compare.sh BUILD ROOTFS
#   BUILD    build.sh's OUT      ROOTFS   the release's root filesystem, unpacked
set -euo pipefail
export LC_ALL=C
B=$1 R=$2 bad=0
symbols() { nm -D --defined-only "$1" | awk '{ print $NF }' | sort -u; }
needs() { readelf -d "$1" | awk '/NEEDED|SONAME/ { print $2, $NF }'; }
section() { readelf -W -S "$1" | awk -v n="$2" '{ for (i = 1; i < NF; i++) if ($i == n) print $(i + 4) }'; }
while read -r stock new path; do
	[ "$(sha256sum <"$R$path" | cut -c1-64)" = "$stock" ] || { echo "$path: this root filesystem has another version"; bad=1; continue; }
	f=$B/files/$new
	if [ "$(head -c 4 "$f" | tail -c 3)" != ELF ]; then
		echo "$(basename "$(dirname "$path")")/$(basename "$path"): text, ${new:0:12}"
		diff "$R$path" "$f" | sed -n 's/^[<>]/  &/p' || true
		continue
	fi
	gone=$({ comm -23 <(symbols "$R$path") <(symbols "$f"); comm -23 <(needs "$R$path" | sort) <(needs "$f" | sort); })
	more=$({ comm -13 <(symbols "$R$path") <(symbols "$f"); comm -13 <(needs "$R$path" | sort) <(needs "$f" | sort); })
	echo "$(basename "$(dirname "$path")")/$(basename "$path"): $(symbols "$f" | wc -l) symbols, code $((0x$(section "$R$path" .text))) -> $((0x$(section "$f" .text))) bytes, ${new:0:12}"
	[ -z "$more" ] || sed 's/^/  added: /' <<<"$more"
	[ -z "$gone" ] || { sed 's/^/  MISSING: /' <<<"$gone"; bad=1; }
done < <(cat "$B"/sets/*)
exit $bad
