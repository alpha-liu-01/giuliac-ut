# Notice

Files in this repository that come from, or are based on, other projects:

| Files | From | Licence |
| --- | --- | --- |
| `kernel/patches/0001`-`0008` | UBports `kernel-android-common` (branch `android14-6.1-halium`), with the original authors; `0001` and `0003` adapted to 6.1.175 | GPL-2.0 |
| `kernel/vhci/0001-Bluetooth-hci_vhci-legacy-SCO-setup-option.patch` | ours, on the kernel's `drivers/bluetooth/hci_vhci.c` (Marcel Holtmann and others) | GPL-2.0 |
| `overlay/system/etc/systemd/{system,user}.conf.d/90-hybris-tls.conf`, `overlay/system/etc/profile.d/hybris_tls_glibc_tunables.sh`, `overlay/system/usr/share/apparmor/hardware/graphics.d/apparmor-easyprof-ubuntu_android16`, `overlay/system/usr/libexec/giuliac/audio-policy` with `giuliac-audio-policy.service` (based on its `audio-policy` and `bluejay-audio-policy.service`; changed: 24-bit inputs instead of float outputs) | the Pixel 6a port, github.com/logicalangel/ubuntu-touch-bluejay (`91489c4`) | GPL-3.0 |
| `overlay/system/var/lib/lxc/android/mount.sh`, `overlay/system/usr/libexec/lxc-android-config/device-hacks`, `overlay/system/usr/share/halium-overlay/vendor/etc/init/*.rc`, `overlay/system/etc/default/lsc-wrapper.d/60-giuliac.conf`, `overlay/system/etc/usb-moded/90-device-specific-config.ini`, `overlay-devel/system/etc/systemd/journald.conf.d/zz-giuliac-bringup.conf` | based on the Pixel 6a port's files of the same purpose, and on lxc-android-config's `mount.sh` | GPL-3.0 |

| `overlay/system/usr/libexec/lxc-android-config/generate-libinput-quirks` | UBports `halium-gki` (`e05c1ebd`, by TheKit), changed to check every absolute axis | GPL-3.0-or-later |
| `overlay/system/usr/share/halium-overlay/vendor/etc/init/hw/init.qcom.usb.rc`, `overlay/system/usr/lib/systemd/system/adbd.service.d/zz-giuliac-ffs-ready.conf`, `tools/reboot-bootloader/reboot-bootloader.c`, `tools/apndb-prefer-mvno.py`, `overlay/system/usr/libexec/giuliac/mms-route.py` (changed: re-adds routes NetworkManager drops) with `giuliac-mms-route.service`, `20-giuliac-mms.conf` and `tmpfiles.d/giuliac-mms.conf`, `overlay/system/usr/libexec/giuliac/bt-autoconnect.py` (changed: state file, log prefix, comments) with `giuliac-bt-autoconnect.service`, `tools/repowerd-config-from-overlay.py` (changed: names, comments, the generated header), `overlay/system/usr/lib/systemd/system/repowerd.service.d/zz-giuliac-sensorfw.conf`, `overlay/system/usr/libexec/giuliac/gnss-netstate.py` (changed: the AIDL HAL, network handle 0) with `giuliac-gnss-netstate.service`, `tools/phone-debug/gnss-monitor.qml` (changed: no coordinates), `tools/biometryd/` (`build.sh` changed: paths, no patch; `Dockerfile`, `aarch64.cmake`, `ubports.gpg`) with `overlay/system/usr/lib/systemd/system/biometryd.service.d/zz-giuliac-biometryd.conf` | stone-ut (the same maintainer's stone port) | GPL-3.0 |
| `overlay/system/usr/libexec/giuliac/qcrilam-bridge.py` | follows the design of audiosystem-passthrough's `impl-qti.c` and `dbus-comms.c` (Jolla, github.com/ubports/audiosystem-passthrough `7035f45`), for the AIDL interface; no code copied | BSD-3-Clause (the original) |
| `overlay/system/usr/libexec/giuliac/netd-stub.py`, `overlay/system/usr/lib/systemd/system/giuliac-netd-stub.service` | based on stone-ut's `netd-stub.py` and `stone-netd-stub.service` (HIDL), for the AIDL interface | GPL-3.0 |
| `overlay/system/usr/lib/giuliac/biometryd/biometryd`, `libbiometry.so.2` (built by `tools/biometryd/build.sh`, unchanged) | UBports biometryd, gitlab.com/ubports/development/core/biometryd (`1005154b`) | LGPL-3.0 |

Not in this repository, fetched by `tools/fetch-inputs.sh` and put into the images: the Pixel 9
port's `vndservicemanager` (UBports `google-zumapro`, Apache-2.0), UBports' `halium-gki` overlays,
the Halium initramfs, libhybris, the Halium 16 system image and the Ubuntu Touch root filesystem.
