# Stage 1: kernel and boot images

Started 2026-11-25, after stage 0 ([stage0-probe.md](stage0-probe.md)). Decisions this stage
follows ([roadmap.md](roadmap.md)): D4 (UBports' standard layout) and D5 (crDroid/LineageOS's
kernel plus UBports' Halium commits, the stock modules unchanged).

Goal: a Halium kernel and the `boot`/`init_boot` images for UBports' layout, built reproducibly from
pinned inputs, and a first boot test that risks nothing on the phone but the boot partitions of the
active slot (backed up in stage 0, and crDroid's published images as a second way back).

Rules (D7): nothing is written to the phone without the maintainer's OK at that moment; `vendor_boot`,
`dtbo`, `vbmeta`, `super` and the firmware partitions are not written in this stage.

## 1. Inputs

Goal: every input fetched by a script and pinned.

| Input | Pinned as | Why |
| --- | --- | --- |
| Kernel source | LineageOS `android_kernel_oneplus_sm8650`, commit `3127ab97bcbbd4a86f7326b48fc3a1fbe6a4c12c` | The running kernel's commit: the stock modules were built against it |
| Halium changes | UBports `kernel-android-common`, branch `android14-6.1-halium`, commits `b38a4a12` to `7e594be7` | Stage 0 item 6 |
| Compiler | AOSP `prebuilts/clang/host/linux-x86`, branch `android16-qpr2-release`, `clang-r563880c` | The stock kernel's compiler (from its version string); Ubuntu clang 21.1.8 as the fallback |
| Halium ramdisk | `halium/initramfs-tools-halium`, release `dynparts`, `initrd.img-touch-arm64` (5,404,482 bytes, 2026-07-13) | What the build tools use |
| Build tools | `halium-generic-adaptation-build-tools`, `main` at `d1df556b` (2026-11-21) | UBports' layout (D4) |

Planned steps: `tools/fetch-inputs.sh` downloads them and checks SHA-256 (git commits for sources),
as stone's did.

Implementation notes (2026-11-25):
- `tools/fetch-inputs.sh [crdroid|kernel|toolchain|all]` is written and passes on this computer.
- The kernel tree needs a second repository beside it: 23 of its symlinks (Kconfig files of OnePlus
  drivers) point into `../sm8650-modules`. The stock `msm_kgsl.ko` names its source
  (`scmversion=g9c789e62f8f7`): LineageOS `android_kernel_oneplus_sm8650-modules` at
  `9c789e62f8f7f76754ff9db257ab08c4e212a6cc` (2026-08-02), now pinned too. It is also where KGSL's
  source is, for UTDeck later.
- The compiler: Gitiles builds the tarball on request, so its checksum is not stable; the script
  checks the extracted `bin/clang-21` (`7202556a...`) instead. `AndroidVersion.txt`: 21.0.0, based on
  r563880c.
- The Halium ramdisk: `initrd.img-touch-arm64`, SHA-256 `da1073d0...`, in `third_party/halium/`
  (to be added to the script in item 5).

## 2. Which Halium commits to take

Planned steps: apply each of UBports' 20 commits on top of `3127ab97` and keep only what the phone
needs:

| Commit | Take | Why |
| --- | --- | --- |
| `b38a4a12` halium.config, `3df58927` SYSVIPC, `547b40aa` no protected GKI modules, `3b3c30c0` Waydroid and snaps, `166f51b1` AppArmor, `994f2f42` Docker and LXD, `7e594be7` tmpfs ACL | yes, as one fragment of ours (`kernel/halium-giuliac.config`) | The fragment keeps `CONFIG_BT` and `CONFIG_RFKILL` as modules (stage 0 item 5), and keeps the stock `LTO_NONE` instead of ThinLTO |
| `a7791e9a` SYSVIPC fields in the `task_struct` padding | yes | Turning SYSVIPC on without changing the module interface |
| `fc6fc7b6`, `bf3528e9`, `e671f5ae`, `eec48043`, `da2cec24` AppArmor | yes | Ubuntu's mediation (stone release item 12) |
| `3922eb5d` binder without an LSM security context | yes | Binder transactions with AppArmor on |
| `dfcc58cc` Bluetooth `READ_SYNC_TRAIN_PARAMS` | later | It changes `bluetooth.ko`, which stays the stock module for now |
| `66c01e47`, `dec934fe`, `b7dd07a6`, `22d77d1b` symbol hooks for MediaTek's Mali | no | Not this hardware |
| `d186c1b9` Pixel symbol list | no | Pixel only |
| `1d239325` libbpf with C23, `a051ea38` readahead hook | if needed | Host build fix; an Android hook that may already be in 6.1.175 |

`FHANDLE` is not in UBports' config: check whether systemd 255 on 24.04 needs it, and add it if so.

Implementation notes (2026-11-25): the taken commits are `kernel/patches/0001`-`0007`, with the
original authors:
- `0001` (SYSVIPC in the padding) did not apply as is: in 6.1.175 `task_struct`'s reserved slots 1-3
  are already used (`saved_state`, `dmabuf_info`, `user_dumpable`). Slots 6-8, the ones the patch
  uses, are still free, so it was ported by hand with the same result.
- `0003` (af_unix mediation): one hunk in `security/apparmor/net.c` conflicted with a newer upstream
  fix (`aa_sock_file_perm` now returns 0 for a socket without `sk` instead of `AA_BUG`); kept the fix
  and applied the patch's `af_select(...)` to the return.
- `0008` is UBports' `1d239325` (libbpf with this computer's glibc, C23 `strchr`), needed after all.
- `0009` is ours: `certs/extract-cert.c` uses `key_pass` outside its `#ifdef USE_PKCS11_ENGINE`
  (a partial backport in the LTS); Android builds use BoringSSL and never compile that branch, a build
  against the host's OpenSSL 3.5 does.
- `FHANDLE` is added (stone needed it for systemd; it only adds two system calls).
- The config fragment is `kernel/halium-giuliac.config`.
- Applying `kernel/patches/` to a clean `3127ab97` gives the same source tree as the one built
  (tree `d6b86b38...`).

## 3. Build

Planned steps:
1. `gki_defconfig`, `vendor/pineapple_GKI.config`, `vendor/oplus/pineapple_GKI.config` (as the
   device tree's `TARGET_KERNEL_CONFIG`), then our fragment. Compare the resulting `.config` with
   the stock one: only the fragment's options may differ.
2. Build `Image` and the in-tree modules (`system_dlkm`'s, for the interface check). No device tree:
   it stays in the stock `vendor_boot`.
3. Interface check: the new `Module.symvers` against the imports of all 905 stock modules (a
   `Module.symvers` mode for `tools/stage0/kmi-check.py`). Every checksum must match and every symbol
   must be there, `shmem_aops` included.

Implementation notes (2026-11-25), `tools/build-kernel.sh`:
- The config differs from the stock one only by the fragment and what it pulls in (AppArmor's
  options, `SECURITY_PATH`, the VT console, SYSVIPC's sysctl and compat, squashfs' options), plus
  `PAHOLE_VERSION` 125 to 131 (this computer's `pahole`, used for the BTF debug data) and
  `RUST_IS_AVAILABLE` (no Rust toolchain; Rust is not used).
- Build: 40 s for `Image` and 377 in-tree modules on 56 threads.
- The version string first carried this computer's user and host name; the script now sets
  `KBUILD_BUILD_USER=build-user` and `KBUILD_BUILD_HOST=build-host`, as the stock kernel has.
  Result: `Linux version 6.1.175-halium-g401c752bf56d (build-user@build-host)`, same clang.
- `Image`: 35,666,432 bytes, SHA-256 `f4451f4c69fa21bd8b55b2b48f9095f94f195115351b7599d3684978d0598b5a`.
- **Interface check** (`kmi-check.py out/kernel/Module.symvers ...`, result in
  `backups/.../kmi-check-halium-build.txt`): the 905 stock modules' 49,445 imports all resolve,
  **0 checksum mismatches, 0 missing**. The Halium options did not touch the interface.
- vermagic: ours `6.1.175-halium-g401c752bf56d SMP preempt mod_unload modversions aarch64`, stock
  `6.1.175-g3127ab97bcbb` with the same flags; with `MODVERSIONS` the kernel does not compare the
  release part.
- KernelSU's `kernelsu.ko` (in the phone's `init_boot`) imports no versioned symbols (it finds them
  at run time) and is built for `6.1.145-android14-11`; it should load on this kernel as on crDroid's.

## 4. First boot test: Android on the new kernel

Goal: prove the kernel and the stock modules before Halium is involved.

Planned steps: a `boot` image with the new kernel only, flashed to slot `_a` with the stock
`init_boot` (crDroid's clean one, without KernelSU) and nothing else changed. crDroid should start
as before; check `uname`, `lsmod` against stage 0's list, Wi-Fi, touch, the display. Way back: the
stage 0 copy of `boot_a`. Try `fastboot boot` first, which writes nothing, if the bootloader
accepts it for a kernel-only image.

Implementation notes (2026-11-25): `tools/mkbootimg-v4.py` (our own, no AVB footer, which the
disabled `vbmeta` does not need). Given the stock kernel, it rebuilds the stock `boot_a` byte for
byte up to its AVB footer. `out/images/boot-test1.img`: our `Image` only, Android 16.0.0 / 2026-09
as the stock header, SHA-256 `29bde69033f95d01ab4ca2fe7421558c7769d8aad4f9ba2ed4b36ece79e81e2e`.
The maintainer gave the OK on 2026-11-25. Everything below ran with `fastboot boot` (the image is
sent to RAM and started once); nothing was written to the phone.

Bootloader: `fastboot getvar unlocked` `yes`, `current-slot` `a`, `max-download-size` 805306368;
`fastboot oem device-info`: "Device unlocked: true", "Device critical unlocked: false".

| Test | Image | Result |
| --- | --- | --- |
| 1 | our kernel only (`boot-test1.img`) | crDroid came up on the **stock** kernel |
| 1b | our kernel plus crDroid's clean `init_boot` ramdisk (`boot-test1b.img`), twice | stock kernel again, 16 s after `fastboot boot`; pstore empty; boot reason still "bootloader" (nothing recorded a crash) |
| 1c | **stock** kernel plus that ramdisk, command line `giuliac.test=1` | stock kernel with `giuliac.test=1` in `/proc/cmdline`: `fastboot boot` does run an image with a ramdisk |
| 1d | as 1b, command line `lsm=landlock,lockdown,yama,loadpin,safesetid,integrity,selinux,smack,tomoyo,apparmor,bpf` (the stock order) | **crDroid runs on our kernel**: `6.1.175-halium-g401c752bf56d` |

Why 1b failed: our fragment, like UBports', puts `apparmor` before `selinux` in `CONFIG_LSM`. Only
the first of the two "major" LSMs is enabled, so SELinux was off, and Android's `init` stops the
boot without SELinux. That order is what Ubuntu Touch needs (AppArmor; Halium's Android container
runs without SELinux), so the config stays; Android tests on this kernel pass the stock order with
`lsm=`. Test 1 (no ramdisk in the image) says nothing about our kernel: the bootloader apparently
starts the flashed `boot` when the RAM image has no ramdisk.

Test 1d, read over adb without root (the clean ramdisk has no KernelSU):
- `sys.boot_completed=1`; SELinux enforcing.
- Modules: **516 loaded, the same set as on the stock kernel** (`/proc/modules`, compared by name).
- Services: **421 registered, the same set** as stage 0's `service list`: composer3, allocator,
  audio, sensors, vibrator, fingerprint, radio, camera, health and the rest are up.
- Wi-Fi connected (so PCIe and the Wi-Fi modules work); LTE in service (EARFCN 66661, band 66);
  Bluetooth on; KGSL present (`Adreno750v2`); charging over USB (battery 84 %, 30.2 °C).
- Display, touch, sound, vibration (the maintainer, 2026-11-25): the 120 Hz display and touch
  work, sound and vibration work.
- Rebooted afterwards: back on the stock kernel `6.1.175-g3127ab97bcbb`, KernelSU root working.

**Test 1 passed.**

## 5. Halium boot images

Planned steps: a deviceinfo with `deviceinfo_bootimg_has_init_boot_partition="true"`: `boot.img`
gets the kernel, `init_boot.img` the Halium ramdisk with an AVB footer for 8 MiB. Open point: the
Halium ramdisk is 5.4 MB gzip-compressed; the tools recompress it to LZ4, which may not fit 8 MiB.
Check, and keep gzip if needed. Then stage 2 (the root filesystem in `system`).

Checked 2026-11-25: 11,960,832 bytes as cpio; 6,269,787 bytes with `lz4 -l -9` (what the build tools
use), against about 8.3 MB usable in `init_boot` (8 MiB minus the header and a 64 KiB AVB footer):
it fits, with about 2 MB for our ramdisk additions. The kernel accepts both gzip and LZ4 ramdisks.

Implementation notes (2026-11-25): `tools/make-halium-images.sh` writes
`out/images/boot.img` (the kernel only; byte-identical to `boot-test1.img`, SHA-256 `29bde690...`)
and `out/images/init_boot.img` (6,574,080 of 8,388,608 bytes, SHA-256 `4790e107...`): the Halium
initrd and halium-gki's `ramdisk-overlay` (commit `e05c1ebd`, as the Pixel 6a port) as two
concatenated LZ4 cpio archives. Checked: both archives are there, and halium-gki's `init`,
`scripts/halium`, `bin/kmod` and `scripts/panic/telnet` win over the initrd's. The repository's
`deviceinfo` describes these images in UBports' format. Not flashed: stage 2 decides how the first
boots start ([stage2-rootfs.md](stage2-rootfs.md), S2).

## Events

- 2026-11-25: plan written. Fetching the kernel at `3127ab97`, UBports' branch since 2026-07-01 and
  `clang-r563880c` into `third_party/`.
- First `make gki_defconfig` failed: `drivers/base/kernelFwUpdate/Kconfig` missing; the symlink needs
  `sm8650-modules` beside the kernel. Fetched it at the stock modules' commit.
- First build: libbpf error with the host's glibc (patch 0008); second: `extract-cert.c` (patch 0009);
  third: built.
- Interface check passed (item 3). Test image ready (item 4).
- Test 1 run (item 4): 1 and 1b came up on the stock kernel; 1c showed `fastboot boot` works; 1d
  booted crDroid on our kernel once SELinux came first in the LSM order.
- The maintainer checked display, touch, sound and vibration on our kernel; rebooted to stock.
