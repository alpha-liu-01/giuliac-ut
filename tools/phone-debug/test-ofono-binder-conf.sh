#!/bin/sh
# Live test of an ofono binder.d file without a new image (run with sudo): a copy of /etc/ofono
# with the file added is bind-mounted over /etc/ofono until the next reboot, and ofono restarted.
# Usage: sudo sh test-ofono-binder-conf.sh /home/phablet/giuliac.conf
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
conf=${1:?usage: test-ofono-binder-conf.sh FILE}
T=/run/giuliac-ofono
mountpoint -q /etc/ofono && umount /etc/ofono
rm -rf "$T"
cp -a /etc/ofono "$T"
mkdir -p "$T/binder.d"
install -m 644 "$conf" "$T/binder.d/$(basename "$conf")"
mount --bind "$T" /etc/ofono
systemctl restart ofono
sleep 8
gdbus call --system --dest org.ofono --object-path / --method org.ofono.Manager.GetModems
