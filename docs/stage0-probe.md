# Stage 0: probe and back up

Started 2026-11-25. The phone runs crDroid 12.12 and stays on it. This stage only reads: every
command runs over adb as root (KernelSU's `su`, item 1), and every partition is streamed to the
computer.
Nothing was written on the phone, flashed, or rebooted.

Goal ([roadmap.md](roadmap.md), stage 0): everything needed to settle decisions D1-D5, and a way
back to the current system.

Where things are (none of it in git, see `.gitignore`):
- `backups/2026-11-25-crdroid-12.12/info/`: the probe's text output (`tools/stage0/collect-info.sh`).
- `backups/2026-11-25-crdroid-12.12/images/`: 31 partitions with `SHA256SUMS`
  (`tools/stage0/export-partitions.sh`).
- `backups/2026-11-25-crdroid-12.12/unpacked/`, `modules/`: boot images taken apart, and the
  stock kernel modules.
- `third_party/crdroid/`: the crDroid build on the phone; `third_party/gki-abi/`: Google's and
  UBports' kernel interface lists.

The backups hold this unit's IMEI and radio calibration (`modemst1`, `modemst2`, `fsg`,
`persist`): keep them private, and keep a second copy off this computer.

## Results at a glance

| # | Question | Answer | What it changes |
| --- | --- | --- | --- |
| 1 | Bootloader | Unlocked: `androidboot.verifiedbootstate=orange` on the kernel command line (`ro.boot` properties say green and locked: spoofed by the installed root modules) | Nothing to unlock |
| 2 | System on the phone | crDroid `v12.12-20260915` (Android 16, `BP4A.251205.006`), `user` build, slot `_a`, on ColorOS 16 firmware; rooted with **KernelSU** (patched `init_boot`) | Archived (item 3); the clean `init_boot` is crDroid's published one |
| 3 | Slot `_b` | An older crDroid's boot images (kernel 6.1.170, patch level 2026-05) with **no logical partitions**: it cannot boot | Switching slots is not a way back |
| 4 | Kernel | `6.1.175-g3127ab97bcbb`, built with Android clang 21 (`r563880c`), `gki_defconfig` plus pineapple fragments | D5 (item 6) |
| 5 | Stock modules | 905 (374 first-stage in `vendor_boot`, 471 in `vendor_dlkm`, 60 in `system_dlkm`), all built against this exact kernel | D5 |
| 6 | Interface check | Against Google's current `android14-6.1` list: 0 checksum mismatches, 1 symbol outside (`shmem_aops`, haptics). Against UBports' 6.1.145 branch: 4 outside, including `pci_ecam_free` for the PCIe driver (Wi-Fi) | **D5: crDroid/LineageOS's kernel plus UBports' Halium commits** |
| 7 | Halium options missing | `SYSVIPC`, `PID_NS`, `USER_NS`, `VT`, `DEVTMPFS`, `FHANDLE`, `SQUASHFS`, AppArmor, `TMPFS_POSIX_ACL` | All in UBports' `halium.config` |
| 8 | Partitions | Boot header v4; `boot` (kernel only), `init_boot` (first ramdisk), `vendor_boot` (vendor ramdisk, DTB, bootconfig), a 100 MB `recovery` (ramdisk only); `super` 14.58 GB full: 7.8 GB of `_a` partitions, 6.7 GB of leftover `-cow` partitions | Stage 1: the Halium ramdisk's place; room for the root filesystem |
| 9 | Display | Panel `AA577 P 3 A0020`, DSC command mode, 1264x2780, modes 60/90/120; composer3 v2, mapper 4.0, AIDL allocator; Adreno driver `V@0762.41` (2025-09-19) | Stage 3 |
| 10 | Q-Sync | `qcom,qsync-enable`, **minimum 30 Hz**, plus OnePlus' own adaptive refresh (ADFR) | UTDeck stage 6 item 4: Q-Sync can go down to 30 fps |
| 11 | GPU | Adreno 750v2, 231-903 MHz, `msm-adreno-tz` governor; KGSL is a module (`msm_kgsl.ko`) | UTDeck's KGSL patches can be a module rebuild |
| 12 | UTDeck's kernel needs | `futex_waitv` present (Wine's fsync), `userfaultfd`, `memory.reclaim`, 39-bit address space, 8 cores online, controller drivers built in (xpad, Steam, PlayStation, Nintendo, `uhid`, `uinput`, `hidraw`) | Better than stone and the Nothing Phone (1) |
| 13 | Hardware seen | Synaptics S3910 touch; Goodix optical fingerprint; alert slider (`oplus,hall_tri_state_key`); Qualcomm HV haptics; IR emitter; NFC (NXP); 6415 mAh battery; 12 GB RAM; 256 GB storage | Stage 4 list |

## 1. Identity and boot state

Implementation notes (2026-11-25):
- `ro.crdroid.display.version` `v12.12-20260915`, `ro.build.flavor` `giuliac-user`,
  `ro.build.date` 2026-09-15. Security patch: system 2026-09-01, vendor 2026-07-01.
  `ro.vendor.build.fingerprint` is ColorOS': `OnePlus/PKG110/OP5D2BL1:16/UKQ1.231108.001/...`.
- `ro.debuggable=0`, so no `adb root`. Root comes from **KernelSU 1.1.1** in its module mode:
  `init_boot_a` is patched (the original `init` renamed `init.real`, plus `kernelsu.ko`), `lsmod`
  lists `kernelsu`, and `/data/adb` has `ksud`, LSPosed (`lspd`), Zygisk (`zygisksu`), Tricky Store
  and a Play Integrity props file. `su` over adb gives `u:r:su:s0`. These spoof the `ro.boot`
  lock state. `kernelsu` is not a stock module: it is left out of item 6.
- Kernel command line: `androidboot`'s `oplusboot.verifiedbootstate=orange` (unlocked); `getprop`
  reports green, as on stone (spoofed properties). Panel
  `qcom,mdss_dsi_panel_AA577_P_3_A0020_dsc_cmd`, touch `s3910:boe`, `oplusboot.prjname=23851`,
  `oplus_region=151`, `cpufreq.default_governor=performance` (the running policies use `walt`).
- SoC: SM8650 (`soc_id` 557, `PINEAPPLE-1-AB`, revision 2.0), board `pineapplep-mtp`.
- CPU: 2 Cortex-A520 (`0xd80`, cpus 0-1, up to 2.27 GHz), 5 Cortex-A720 (`0xd81`, policies 2 = cpus
  2-4 up to 3.15 GHz and 5 = cpus 5-6 up to 2.96 GHz), 1 Cortex-X4 (`0xd82`, cpu 7, 3.30 GHz).
  Governor `walt` (Qualcomm's scheduler module). UTDeck's sampler has to read these four policies.
- Memory: 11.0 GiB visible (12 GB part), zram 6 GiB (lz4), swappiness 100.
- Qualcomm firmware (`/vendor/firmware_mnt/verinfo/ver_info.txt`): meta build
  `Lanai.LA.1.0.r1-00905-STD.PROD-1` (2026-05-16), modem `MPSS.DE.5.0-02708`, baseband string
  `Q_V1_P14`. These come from the ColorOS firmware under crDroid and must not change.

## 2. Partition backups

Implementation notes (2026-11-25): `tools/stage0/export-partitions.sh` streamed 31 partitions in
2 min 43 s; for each, the SHA-256 computed on the phone equals the copy's:
- the boot chain of **both** slots: `boot`, `init_boot`, `vendor_boot`, `dtbo`, `vbmeta`,
  `vbmeta_system`, `vbmeta_vendor`, `recovery`;
- this unit's own data: `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`, `oplusdycnvbk`,
  `oplusstanvbk_a`/`_b`, `mdm1oemnvbktmp`, `devinfo`, `misc`;
- the active slot's `vendor_dlkm`, `system_dlkm`, `vendor`, `odm` (EROFS images, for reading
  offline).

Not copied: the firmware partitions (`modem`, `dsp`, `xbl`, ...; they come from the ColorOS
package), `super` as a whole (the crDroid zip rebuilds it), and userdata.

The way back to the current system, if a later stage breaks it: flash the `_a` boot chain from
these copies, or install the archived crDroid zip from its recovery (item 3).

## 3. The crDroid build

crDroid for giuliac is official (maintainer Pranav Vashi, neobuddy89). SourceForge still has the
exact build on the phone, `crDroidAndroid-16.0-20260915-giuliac-v12.12.zip` (3,243,619,919 bytes),
and its recovery images. Newer ones exist: 12.13 (2026-10-29), 12.14 (2026-11-19) and **13.1,
Android 17** (2026-11-23). The phone must not take them (roadmap D3).

The device tree is `crdroidandroid/android_device_oneplus_giuliac` and `..._sm8650-common`; the
kernel commit `3127ab97` is in LineageOS's `android_kernel_oneplus_sm8650` ("Merge
'android14-6.1-lts' into 16.0", 2026-07-19). The kernel link in crDroid's OTA file
(`crdroidandroid/android_kernel_oneplus_giuliac`) returns 404.

Implementation notes (2026-11-25): downloaded to `third_party/crdroid/`; the zip is a payload-only
OTA package (`payload.bin`, signed by SignApk), 3,243,619,919 bytes as listed by SourceForge.
Compared with the phone's `_a` copies:
- `boot`: identical to `20260915-boot.img`.
- `init_boot`: different. The ramdisks differ only in KernelSU's changes (`init` replaced,
  `init.real` = crDroid's `init`, `kernelsu.ko` added); every other file is identical.
  `20260915-init_boot.img` is the clean one, to flash when the phone goes back to crDroid.
- `vendor_boot`, `dtbo`, `vbmeta`, `recovery`: the bytes differ, but only in AVB's data (the hash
  footer at the end of each image, and the signed descriptors in `vbmeta`): 252, 1813, 1827 and
  607 bytes. What they cover is identical (for `vendor_boot`, the vendor ramdisk and the DTB have the
  same SHA-256). The published images and the zip's payload were signed separately.
- `vbmeta` (phone and published): flags 3 (hashtree and verification off), rollback index 0. The
  bootloader therefore does not check `boot` or `init_boot`: our own images need no change to
  `vbmeta`.

So the phone runs exactly crDroid 12.12 `20260915`, plus KernelSU in `init_boot`.

## 4. Boot images

Read with `tools/stage0/bootimg-info.py` (our own header reader; AOSP's `unpack_bootimg.py` was
not run). All header v4, page 4096:

| Image | Contents (slot `_a`) |
| --- | --- |
| `boot` | kernel only (35.7 MB, uncompressed `Image`), no ramdisk, empty command line, Android 16 / 2026-09 |
| `init_boot` | the generic first ramdisk (3.3 MB, LZ4 legacy), patched by KernelSU (crDroid's own: 2.9 MB) |
| `vendor_boot` | one "platform" vendor ramdisk (17.3 MB, with the 374 first-stage modules), the DTB (3.2 MB), command line `sysctl.kernel.firmware_config.force_sysfs_fallback=1 bootconfig`, bootconfig `androidboot.hardware=qcom`, `load_modules_parallel=true`, `usbcontroller=a600000.dwc3`, ... |
| `recovery` | a ramdisk only (20.2 MB): crDroid's recovery, using the kernel in `boot` |

For stage 1 (D4, UBports' layout): the Pixel 6a puts the Halium ramdisk in `boot`; here the
generic ramdisk lives in `init_boot`, and the bootloader joins `init_boot`'s and `vendor_boot`'s
ramdisks. The Halium ramdisk either replaces `init_boot`'s, or goes into `boot` with `init_boot`
left empty: to read in UBports' `halium-gki` and the build tools'
`deviceinfo_bootimg_has_init_boot_partition`.

## 5. Kernel config

From `/proc/config.gz`. Already there: binderfs, `IPC_NS`, `NET_NS`, `UTS_NS`, cgroup v2 with the
memory controller, `MEMCG`, `OVERLAY_FS`, `EROFS`, `EXT4`, `F2FS`, `BLK_DEV_LOOP`, USB configfs with
FunctionFS and NCM (RNDIS as a module), `ZRAM` (module), `HIDRAW`, `UHID`, `INPUT_UINPUT`,
`SECCOMP_FILTER`, `UCLAMP_TASK`, `PREEMPT`, HZ 250, 4 KB pages, `ARM64_VA_BITS=39`, `MODVERSIONS`,
`MODULE_SIG` (not forced). `DRM_MSM` is off (the GPU is KGSL only, as expected).

Missing for Halium and Ubuntu Touch, and all set by UBports' `halium.config`: `SYSVIPC`, `PID_NS`,
`USER_NS`, `VT`, `DEVTMPFS`, AppArmor (with Ubuntu's mediation patches), `SQUASHFS`,
`TMPFS_POSIX_ACL`/`XATTR`, the anbox binder names, two netfilter options; and
`MODULE_SIG_PROTECT` off. `FHANDLE` is not in `halium.config`: check in stage 1 whether systemd
256 still needs it (it did on stone).

`halium.config` makes `CONFIG_BT` and `CONFIG_RFKILL` built in. Here, as on the Pixel 6a, they are
modules in `system_dlkm` (`bluetooth.ko`, `rfkill.ko`, `hidp.ko`, `rfcomm.ko`), and vendor
modules depend on them (`cfg80211.ko` for Wi-Fi and `btpower.ko` on `rfkill`): keep them as modules (the Pixel 6a port's `bluejay.config` does the same).

## 6. D5: which kernel the stock modules accept

Goal: know, before building anything, whether the stock modules (which the port keeps) load on
UBports' generic kernel, or need the kernel they were built with.

`tools/stage0/kmi-check.py` reads every module's list of imported symbols with their checksums
(the `__versions` section; with `MODVERSIONS` the kernel compares these checksums, not the
version string) and compares it with a GKI symbol list (`android/abi_gki_aarch64.stg`).

Implementation notes (2026-11-25), 905 modules, 49,445 imports
(`backups/.../kmi-check.txt`, `kmi-check-ubports-6.1.145.txt`):

| Against | Checksum mismatches | Symbols not in the list and not from another module |
| --- | --- | --- |
| Google `android14-6.1`, head (8,912 symbols) | 0 | `shmem_aops` (`qcom-hv-haptics.ko`, 2 copies) |
| UBports `android14-6.1-halium` `7e594be7` (2026-10-20, **6.1.145**, 8,521 symbols) | 0 | `shmem_aops` (haptics), `pci_ecam_free` (`pci-msm-drv.ko`: the PCIe controller, which the Wi-Fi chip sits on), `__tty_port_tty_hangup` (`cdc-acm`, `rfcomm`, `usbserial`), `__tracepoint_android_vh_gic_resume` (`msm_show_resume_irq`, debug) |

What this means:
- The stock modules keep to Google's interface: no checksum differs. So a 6.1 kernel with the same
  interface **and the same symbols** loads them unchanged.
- UBports' branch is 30 releases older (6.1.145) and lacks symbols the modules were built against:
  with it, PCIe (so Wi-Fi), the haptics and some Bluetooth/USB-serial modules would not load.
  Moving that branch up to 6.1.175 is a large merge.
- UBports' own changes are small: 20 commits on top of `android14-6.1-2025-08`, from `b38a4a12`
  ("Introduce halium.config", 2026-07-24) to `7e594be7`: the config, SYSVIPC fields placed in
  Android's reserved `task_struct` padding (so the interface stays the same), AppArmor's Ubuntu
  patches (af_unix mediation, net rules compatibility, `query_label`), a binder fix for LSMs without
  a security context, a GKI symbol-hook mechanism (for MediaTek's Mali), and a Bluetooth fix.
- `shmem_aops` is outside even Google's list, so crDroid/LineageOS's kernel exports it on top of
  GKI: only that kernel loads the haptics module as it is.

**Recommendation for D5: crDroid/LineageOS's kernel at `3127ab97`, plus UBports' Halium commits,
with BT and RFKILL kept as modules.** The stock modules then load unchanged (same source, same
symbols). Check after the build: compare the new `Module.symvers` with the stock modules' imports
(a `Module.symvers` mode for `kmi-check.py`); a checksum that changed means a Halium option touched
the interface. KGSL stays a separate module (`graphics-kernel` in `sm8650-modules`), for UTDeck
later.

## 7. Android side: HALs and display

From the VINTF manifests, `service list` and `dumpsys SurfaceFlinger`:
- Display: `android.hardware.graphics.composer3` AIDL v2 (Qualcomm's composer service), mapper
  HIDL 4.0, allocator AIDL. Adreno EGL and Vulkan (`vulkan.adreno.so`), driver `V@0762.41`
  (2025-09-19). `vendor.gralloc.disable_ubwc=0`: compressed buffers are in use (stage 3 risk).
- `/dev/dri/card0` and `renderD128` belong to `msm_drm` (`qcom,sde-kms`, the display controller);
  connectors `DSI-1` (modes `1264x2780x{60,90,120}cmd`) and a virtual one.
- Panel node (from `/sys/firmware/fdt`, decompiled): `qcom,mdss-dsi-panel-type = "dsi_cmd_mode"`,
  timings `sdc_fhd_120`, `sdc_fhd_90`, `sdc_fhd_60`, `oplus_fhd_120`;
  `qcom,mdss-dsi-qsync-min-refresh-rate = <30>`, `qcom,qsync-enable`; OnePlus ADFR commands
  (`adfr-min-fps`, `adfr-high-precision-fps`). The display-config service is running.
- HAL families present: audio (Qualcomm PAL/AGM), Bluetooth and Bluetooth audio, camera provider and
  OnePlus camera services, fingerprint (Goodix, `oplus_fp_input`), GNSS, health, IR, NFC (NXP),
  radio (Qualcomm and OnePlus IMS), sensors, thermal, USB and USB gadget, vibrator, Wi-Fi with
  hostapd and supplicant, Dolby, `vendor.lineage.livedisplay`/`health`/`touch`,
  `vendor.oplus.hardware.charger`.

## 8. Hardware nodes

- Input: `touchpanel`, `gpio-keys`, `pmic_pwrkey`, `pmic_resin` (usually volume down on Qualcomm), the alert slider
  `oplus,hall_tri_state_key`, `qcom-hv-haptics`, `oplus_fp_input`, headset jack events.
- Sound card `pineapple-mtp-snd-card` (Qualcomm audio through PAL/AGM, like stone's, not plain ALSA).
- Power supply: `battery` (6,415,000 uAh design, Li-ion), `usb`, a UCSI source through
  `pmic_glink`. Charging stays the vendor's (OnePlus charger HAL and kernel modules).
- GPU: `/sys/class/kgsl/kgsl-3d0`, Adreno750v2, 12 levels 231-903 MHz.
- Devices: `/dev/kgsl-3d0` `system:system 0666`; `/dev/uinput` and `/dev/uhid` `uhid:uhid 0660`;
  `dma_heap` has `system`, `qcom,system`, `qcom,display`, `qcom,ubwcp` and secure heaps.

## 9. Super and the room for Ubuntu Touch

`lpdump` (virtual A/B, metadata 10.2): only `_a` logical partitions exist: `odm` 1.81 GB, `product`
2.76 GB, `system` 1.12 GB, `system_ext` 1.33 GB, `vendor` 0.76 GB, `vendor_dlkm` 49 MB,
`system_dlkm` 6.6 MB. Plus five `-cow` partitions (odm, product, system, system_dlkm, system_ext;
6.75 GB) left from crDroid's install: the snapshot state is "none" (merged) and the partitions are
mapped as plain linear devices, but the space is still taken. `super` has no free space.

For stage 1/2: UBports' layout puts the root filesystem in `system` (the Pixel 6a uses 5 GiB).
Removing the `-cow` leftovers (in fastbootd) frees 6.75 GB; whether `product` and `system_ext`
(crDroid's, not used by the Halium GSI) can go too is for stage 2. Nothing is changed in stage 0.

## Open items

1. Download and compare: crDroid's published `20260915-*.img` against the phone's `_a` copies.
2. A copy of the backups off this computer (the maintainer).

Closed 2026-11-25 (the maintainer): the firmware under crDroid is ColorOS 16, installed as crDroid's
instructions say; D5 (kernel), D7 (ground rules) and D8 (Fizz, Canada) decided, see the roadmap.
The phone's data is backed up and restored on another phone, so userdata may be wiped.

## Events

- 2026-11-25: crDroid's `su` works over adb; recorded decisions D1, D3, D4 in the roadmap.
- `collect-info.sh`: 48 files in 16 s.
- `export-partitions.sh`: 31 partitions, all checksums equal.
- Running AOSP's downloaded `unpack_bootimg.py` was refused by the session's permission check; wrote
  `bootimg-info.py` instead (reads headers and splits images, nothing else).
- The partitions are EROFS, which this computer cannot read without `erofs-utils`; the module trees
  were copied from the running phone with `tar` over adb instead.
- `kmi-check.py` against Google's and UBports' symbol lists: result in item 6.
- Started the download of the crDroid 12.12 zip and its images to `third_party/crdroid/`.
- The downloads finished; comparison in item 3. KernelSU found in `init_boot` (item 1).
- The maintainer's answers recorded (ColorOS 16 firmware, D5, D7, D8 Fizz). Fizz checked on the
  phone: registered on LTE band 66 (EARFCN 66961), network 302 490, carrier aggregation, Wi-Fi
  calling registered.
- **Stage 0 done** (2026-11-25). The only open item is the maintainer's second copy of the backups.
  Next: [stage1-kernel.md](stage1-kernel.md).

## Sources

- crDroid for giuliac: https://sourceforge.net/projects/crdroid/files/giuliac/ and the OTA file
  https://github.com/crdroidandroid/android_vendor_crDroidOTA (`giuliac.json`, branch `16.0`)
- LineageOS's kernel: https://github.com/LineageOS/android_kernel_oneplus_sm8650 (commit `3127ab97`)
- Google's GKI interface list: https://android.googlesource.com/kernel/common/+/refs/heads/android14-6.1/android/abi_gki_aarch64.stg
- UBports' generic kernel: https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common
  (branch `android14-6.1-halium`, `arch/arm64/configs/halium.config`)
- The Pixel 6a port's kernel notes: https://github.com/logicalangel/ubuntu-touch-bluejay (`deviceinfo`)
- Boot image layouts: AOSP `system/tools/mkbootimg`, `include/bootimg/bootimg.h`
