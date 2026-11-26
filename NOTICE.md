# Notice

Files in this repository that come from, or are based on, other projects:

| Files | From | Licence |
| --- | --- | --- |
| `kernel/patches/0001`-`0008` | UBports `kernel-android-common` (branch `android14-6.1-halium`), with the original authors; `0001` and `0003` adapted to 6.1.175 | GPL-2.0 |
| `overlay/system/etc/systemd/{system,user}.conf.d/90-hybris-tls.conf`, `overlay/system/etc/profile.d/hybris_tls_glibc_tunables.sh`, `overlay/system/usr/share/apparmor/hardware/graphics.d/apparmor-easyprof-ubuntu_android16` | the Pixel 6a port, github.com/logicalangel/ubuntu-touch-bluejay (`91489c4`) | GPL-3.0 |
| `overlay/system/var/lib/lxc/android/mount.sh`, `overlay/system/usr/libexec/lxc-android-config/device-hacks`, `overlay/system/usr/share/halium-overlay/vendor/etc/init/*.rc`, `overlay/system/etc/default/lsc-wrapper.d/60-giuliac.conf`, `overlay/system/etc/usb-moded/90-device-specific-config.ini`, `overlay-devel/system/etc/systemd/journald.conf.d/zz-giuliac-bringup.conf` | based on the Pixel 6a port's files of the same purpose, and on lxc-android-config's `mount.sh` | GPL-3.0 |

| `overlay/system/usr/libexec/lxc-android-config/generate-libinput-quirks` | UBports `halium-gki` (`e05c1ebd`, by TheKit), changed to check every absolute axis | GPL-3.0-or-later |
| `overlay/system/usr/share/halium-overlay/vendor/etc/init/hw/init.qcom.usb.rc`, `overlay/system/usr/lib/systemd/system/adbd.service.d/zz-giuliac-ffs-ready.conf`, `tools/reboot-bootloader/reboot-bootloader.c` | stone-ut (the same maintainer's stone port) | GPL-3.0 |

Not in this repository, fetched by `tools/fetch-inputs.sh` and put into the images: the Pixel 9
port's `vndservicemanager` (UBports `google-zumapro`, Apache-2.0), UBports' `halium-gki` overlays,
the Halium initramfs, libhybris, the Halium 16 system image and the Ubuntu Touch root filesystem.
