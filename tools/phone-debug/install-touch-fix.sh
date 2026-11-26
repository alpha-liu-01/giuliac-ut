#!/bin/sh
# Live install of giuliac-ut's touchpanel fix on a phone installed before the image had it.
# /etc/udev/rules.d is a persistent writable path; udev reads only *.rules files there, so the
# script can sit beside the rule. The image's own copy is /usr/lib/udev/rules.d/
# 70-giuliac-touchpanel.rules with /usr/libexec/giuliac/fix-abs-ranges; this one has its own
# name, so both may run (the second finds nothing left to fix).
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
D=/etc/udev/rules.d
install -m 755 -o root -g root /home/phablet/fix-abs-ranges "$D/giuliac-fix-abs-ranges"
cat >"$D/69-giuliac-touchpanel-live.rules" <<'RULE'
# giuliac-ut live install: fix the touchpanel's degenerate axis ranges each time its input
# device appears, before the compositor opens it.
ACTION=="add", SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="touchpanel", RUN+="/etc/udev/rules.d/giuliac-fix-abs-ranges $devnode"
RULE
chmod 644 "$D/69-giuliac-touchpanel-live.rules"
udevadm control --reload
ls -l "$D"
sha256sum "$D/giuliac-fix-abs-ranges"
echo "installed; cold-boot to test"
