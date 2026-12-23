# Roadmap: Ubuntu Touch on the OnePlus Ace 5 (giuliac)

Written 2026-11-25, before anything is flashed. This is the top-level plan for the port. Each stage
below gets its own document when it starts (as stone's `roadmap-halium14.md`,
`roadmap-hardware.md` and `roadmap-release.md` did), with the same items: goal, planned steps,
implementation notes, events.

The goal: a **fully working Ubuntu Touch** on the OnePlus Ace 5 (`PKG110`, codename `giuliac`,
Snapdragon 8 Gen 3, Adreno 750), first as a daily phone, then as UTDeck's and dolphin-ut's main test
device. What UTDeck needs from the port is in [stage6-new-phone.md](stage6-new-phone.md); this
document does not repeat it, only places it in the order of work.

Related repositories:
- `stone-ut`: the finished Redmi Note 12 5G port (Halium 14, kernel 5.4). Its documents are the
  reference for every step here.
- `UTDeck`: PC games on Ubuntu Touch (Wine, DXVK, Turnip over KGSL).
- `dolphin-ut`: the Dolphin emulator for Ubuntu Touch.

## Terms

The terms in [stage6-new-phone.md](stage6-new-phone.md) (Halium, GSI, vendor, HAL, GKI, KMI, KGSL,
Turnip, composer, Q-Sync) apply here too. A few more:
- *init_boot* = the partition that, on phones launched with Android 13 or later, holds the first
  ramdisk (the small file system the kernel starts first). `boot` then holds only the kernel.
- *vendor_dlkm* / *system_dlkm* = partitions with kernel modules (drivers built as separate files):
  the vendor's, and Google's generic ones.
- *dynamic partitions* / *super* = one big partition (`super`) split into logical ones (`system`,
  `vendor`, ...) that can be resized from fastbootd (the fastboot mode run by the phone's userspace).
- *virtual A/B* = the inactive slot's logical partitions are not real copies but snapshots, so
  "switch to the other slot" is not a working fallback (stone's feasibility probe met this).
- *device tarball* / *system-image* = UBports' way to ship a port's files and to update the whole
  system over the air (OTA). stone did not use it, so it has no OTA (stone's release item 7).
- *deviceinfo* = the file that describes a port to UBports' build tools
  (`halium-generic-adaptation-build-tools`).

## What is known on 2026-11-25

From the read-only probe in [stage6-new-phone.md](stage6-new-phone.md), plus GitHub:
- The phone runs **crDroid 12.12** (based on LineageOS 23; Android 16, `BP4A.251205.006`). The kernel string
  `6.1.175-g3127ab97bcbb` is commit `3127ab97` of LineageOS's `android_kernel_oneplus_sm8650`
  ("Merge 'android14-6.1-lts' into 16.0", 2026-07-19). So the running kernel's source is public.
- LineageOS supports the phone officially (`giuliac`, wiki: version 23.2, maintainers chandu078 and
  madmax). Its install guide needs the stock Android 16 firmware (ColorOS 16) installed first: the
  modem, DSP and bootloader firmware come from ColorOS, the rest from LineageOS.
- LineageOS's sources: `android_device_oneplus_giuliac` (branch `lineage-23.2`),
  `android_device_oneplus_sm8650-common`, `android_kernel_oneplus_sm8650`,
  `android_kernel_oneplus_sm8650-modules` (KGSL is a module here:
  `qcom/opensource/graphics-kernel`), `android_kernel_oneplus_sm8650-devicetrees`. All of them now
  also have **`lineage-24.0`** branches (pushed November 2026): the next Android version is coming
  to this phone, and Halium 16 is built for Android 16.
- The board config: boot header v4, a separate `init_boot`, `vendor_boot`, `vendor_dlkm` and
  `system_dlkm`, kernel built from `gki_defconfig` plus Qualcomm's and OnePlus' `pineapple`
  fragments, LZ4 ramdisks.
- No Ubuntu Touch, Droidian or postmarketOS port of this phone (or the OnePlus 13R, `giulia`)
  exists.
- The closest example is the Pixel 6a's Halium 16 port (`logicalangel/ubuntu-touch-bluejay`):
  Ubuntu Touch 24.04-2.x, Halium 16, UBports' generic `android14-6.1-halium` kernel with the stock
  vendor modules, UBports' standard layout (deviceinfo, the Halium "dynparts" ramdisk, the root
  filesystem in a 5 GiB `system` partition). Unlike this phone, the Pixel 6a has no `init_boot`.

## Decisions to make before stage 1

Each decision is open until the maintainer settles it; the answer is then written here with its date,
as stone's release item 6 did.

### D1. Which system: Ubuntu Touch 24.04-2.x, 26.04-1.x, Droidian, or something else

| Option | For | Against |
| --- | --- | --- |
| **Ubuntu Touch 24.04-2.x** | Same base as stone, so stone's fixes carry over. UTDeck and dolphin-ut are built and measured against it (Mir 1.8, Qt 5, Lomiri's Wayland protocols, which UTDeck's Wine patches expect). Halium 16 ports already run it (Pixel 6a, Pixel 9). | UBports calls the 2.x branches development branches (1.x is the stable line). A move to 26.04 will come later anyway. |
| **Ubuntu Touch 26.04-1.x** | The future base: newer systemd (259), Qt 6 groundwork, Mir 2 work. Avoids one later move. | As of June 2026 a hidden "daily" channel for about ten devices, with no release date; some devices were dropped from it again. A new phone and a new base at once means two unknowns per bug. UTDeck's Wayland and Mir assumptions would have to be checked again. |
| **Droidian** (Debian + Phosh) | Phosh's compositor has the Wayland protocols games want (viewporter, relative pointer, pointer locking). Droidian's new display stack (`lindroid-drm`, `libgbm-hybris`, September 2026) aims at GBM over libhybris, which is exactly what UTDeck's X11 problem needs. | stone dropped it: no generic root filesystem for a new Android version (api34 then). Halium 16 / Android 16 support not seen. UTDeck and dolphin-ut target Ubuntu Touch (Lomiri, click packages). |
| **Mainline kernel** (postmarketOS, or Ubuntu Touch on mainline) | The Snapdragon 8 Gen 3 is well supported upstream: a real `msm` GPU driver, so GBM, DRI3, freedreno OpenGL and Turnip without patches, and VRR through the kernel's display API. ARMDeck already goes this way on a OnePlus 8. | No OnePlus panel, touch, charger, audio, modem or camera drivers upstream: months of kernel work, and the charger is a OnePlus part (hardware safety). This is the opposite of UTDeck's reason to exist (a phone that stays a phone). |
| Sailfish OS, others | | Closed parts, small Halium 16 support, not where our software runs. |

**Recommendation:** Ubuntu Touch **24.04-2.x** on Halium 16, built so that the root filesystem can
be swapped for 26.04-1.x later without reworking the port (D4 makes that a channel switch). Look at
26.04's state again when stage 3 is done. Watch Droidian's `libgbm-hybris` for UTDeck's X11 work
whichever system is chosen.

**Decision (2026-11-25, the maintainer): Ubuntu Touch 24.04-2.x.**

### D2. Halium version

Halium 16, matched to the phone's Android 16 vendor ([stage6-new-phone.md](stage6-new-phone.md),
section 4): there is no `halium-15.0`, and a matched Halium avoids checking each vendor interface by
hand. UBports' CI builds the generic Halium 16 GSI. **Recommendation: settled, unless stage 0 finds
a reason against it.**

### D3. The Android base: which vendor and firmware the port is built on

- **LineageOS 23.2 on ColorOS 16 firmware** (what is on the phone now). Public device tree, kernel
  and module sources; Halium itself is built from LineageOS, so its properties and HAL list match;
  the Pixel 6a port reasons the same way.
- **Stock ColorOS 16.** OnePlus' own vendor and `odm` (and its `my_*` partitions), possibly better
  camera tuning, but no public sources, and anything we fix in the vendor is a binary patch.

**Recommendation: LineageOS 23.2**, pinned to one build that is archived in `third_party/` with
its SHA-256 (LineageOS deletes old builds; stone needed a mirror release for the same reason), with
the ColorOS firmware version written down. **Do not let the phone update to LineageOS 24** before
a matching Halium exists. **Never flash an older ColorOS firmware** than the one installed
(anti-rollback).

**Decision (2026-11-25, the maintainer): crDroid 12, the build on the phone** (12.12, Android 16,
based on LineageOS 23; it uses LineageOS's `sm8650` kernel and device tree). It is close enough to
LineageOS 23.2 for the reasons above. Read on the phone the same day: a `user` build
(`ro.debuggable=0`, so no `adb root`), rooted by the maintainer with KernelSU (patched `init_boot`),
which gives a root shell over adb. The firmware under it is ColorOS 16, installed as crDroid's
instructions say. The same rules apply: the exact crDroid build is archived with its SHA-256, and the phone does
not update to crDroid 13 (LineageOS 24) or to a different ColorOS firmware.

### D4. Port layout: UBports' standard one, or stone's own

- **stone's layout:** a busybox initramfs of our own, the root filesystem filling userdata, the
  overlay copied in on every boot, fixes that patch installed binaries checked by SHA-256. It was
  fast to iterate on, but it left OTA updates, the installer and the device page as this
  repository's own work (stone release items 6-9), and broke `apt` once (bind mounts, item 7).
- **UBports' standard GKI layout** (as the Pixel 6a): deviceinfo, the Halium "dynparts" ramdisk,
  the root filesystem in the `system` logical partition, the device files as a device tarball, the
  unified recovery. OTA through system-image, the UBports Installer and CI come with it. On a GKI
  phone the generic ramdisk already handles what our initramfs would have to learn (first-stage
  modules from `vendor_boot`, dynamic partitions).

**Recommendation: the standard layout from the start.** stone's tools (the `trace`, `logs` and
`disk` debug images, the phone-debug scripts) are rebuilt on top of it as ramdisk-overlay hooks.
Open point to read in stage 1: where the Halium ramdisk goes on a phone with `init_boot` (the
Pixel 6a has none).

**Decision (2026-11-25, the maintainer): UBports' standard layout.**

### D5. The kernel

- **(a) UBports' generic `android14-6.1-halium`** with the stock vendor modules unchanged. What
  the Pixel 6a does. Risk: the stock modules were built by LineageOS against LineageOS's kernel,
  not Google's signed GKI; if the two kernels' module interfaces differ, modules refuse to load.
- **(b) LineageOS's `android_kernel_oneplus_sm8650`** (the running source) with Halium's config
  options added, and the modules rebuilt from `sm8650-modules`. Always consistent, and KGSL can be
  patched (UTDeck: priorities, the 2 s timeout, UBWC). Costs a module build setup.

**Recommendation: decide in stage 0** by comparing the stock modules' symbol checksums
(`modversions`) with each kernel's `Module.symvers`. If (a) matches, start with (a): it is the kernel
UBports maintains. Either way, KGSL is a separate module (`graphics-kernel`), so UTDeck can patch it
later without changing the kernel choice. Check in both: UBports' AppArmor patches (stone release
item 12), `CONFIG_ARM64_VA_BITS` (Wine needs 11.15 or later with 39 bits), `futex_waitv`, zram,
cgroup v2 memory controller.

**Stage 0 result (2026-11-25, [stage0-probe.md](stage0-probe.md) item 6):** the stock modules match
Google's interface exactly (no checksum differs), but UBports' branch is at 6.1.145 and lacks four
symbols they use, among them the PCIe driver's (so Wi-Fi). UBports' own Halium changes are only 20
commits. **New recommendation: (b) without the module rebuild**: crDroid/LineageOS's kernel at
`3127ab97` plus UBports' Halium commits (config, SYSVIPC in the reserved padding, AppArmor
patches), with Bluetooth and rfkill kept as modules, and the stock modules unchanged. To confirm
after the first build by comparing the new `Module.symvers` with the stock modules.

**Decision (2026-11-25, the maintainer): crDroid/LineageOS's kernel plus UBports' Halium commits.**

### D6. Repositories

- This repository: documents, deviceinfo, the overlay, build and fetch scripts, config fragments.
- No kernel fork until a source change is needed (stone's rule): a config fragment and patches
  here, against a pinned commit.
- A place in UBports' GitLab community-ports group later (needed for CI and OTA), asked for in the
  UBports porting channel.
- The Nothing Phone (3) gets its own repository when its stage comes.

### D7. Ground rules (from stone and UTDeck)

Proposed to carry over unchanged:
- Live tests run on the phone first; fixes go into the repository after; the maintainer flashes and
  commits.
- Nothing is written to the phone (flash, erase, slot change) without the maintainer's OK at that
  moment. `vendor_boot`, `dtbo`, `vbmeta`, `super` and the firmware partitions are not written
  without a decision recorded in a document first.
- Hardware safety: charging, thermal limits, panel timings, voltages and audio levels stay at the
  vendor's values and are changed only through the vendor's own services.
- Every problem goes into a lessons list when it happens.
- The repository is kept publishable from the first commit (no personal data, a `SOURCES.md` for
  every binary shipped), so stone's cleanup item is not needed.

**Decision (2026-11-25, the maintainer): these rules apply.** The same day the maintainer moved the
phone's data to another phone: wiping the phone's userdata is allowed. Each flash is still announced
and confirmed when it happens.

### D8. Variants

Only `giuliac` (`PKG110`, China) is tested. The OnePlus 13R (`giulia`) has its own LineageOS device
tree; it stays "untested" until someone reports. Check in stage 0 whether `PKG110`'s radio bands fit
the maintainer's carrier (stone's carrier was a Canadian MVNO), since calls and data are part of
"fully working".

**Decision (2026-11-25, the maintainer): Fizz, Canada** (the same carrier as stone: MCC/MNC
302/500, so stone's APN rule for Fizz carries over). Under crDroid the phone is registered on LTE
band 66 (EARFCN 66961) on network 302 490, with carrier aggregation and Wi-Fi calling.

## Stages

### Stage 0: probe and back up (no writes)

Goal: everything needed to decide D1-D5, and a way back.
1. `fastboot getvar unlocked` and the kernel command line (properties can be spoofed; stone's
   feasibility point 3).
2. As root (crDroid's `su` over adb; images streamed to the computer, nothing written on the
   phone): `/proc/config.gz`,
   `lsmod`, the module lists, `lpdump` (sizes of `super` and its logical partitions, snapshot
   state), the partition table, both slots' `boot`, `init_boot`, `vendor_boot`, `dtbo`, `vbmeta`
   exported, the panel's device tree node with its Q-Sync minimum, the VINTF manifest (HAL list),
   CPU layout and thermal zones, the battery and charger nodes.
3. Archive the exact crDroid build and record the ColorOS firmware version (baseband, `xbl`).
4. The module interface check for D5.
5. UTDeck's stage 0 probe, read-only, on Android (kernel features, KGSL, memory).

Done when: the D1-D5 answers are recorded, and the backups are on the computer with checksums.

### Stage 1: kernel and boot image

Goal: a kernel per D5 and a boot image per D4, built reproducibly (`tools/fetch-inputs.sh`, pinned
inputs, as stone), not yet flashed. Halium's config check passes. First test with `fastboot boot`
if the bootloader allows it (nothing written); otherwise flash only `boot`/`init_boot` of the active
slot, with the stage 0 backups ready.

Done when: the phone reaches a shell over USB networking (ssh) with the stock modules loaded.

### Stage 2: Halium 16 and Ubuntu Touch to a shell

Goal: the Halium 16 GSI in its container starts the vendor's services; the Ubuntu Touch root
filesystem boots; ssh over **Wi-Fi** works from the first boot (the phone has one USB port, and
UTDeck needs it for controllers; [stage6-new-phone.md](stage6-new-phone.md), section 6). Persistent
logging from the start of boot (stone release items 14 and 15: the start of the journal and logcat
were lost).

Done when: `ssh` over Wi-Fi after a cold boot, and the vendor HAL list running in the container.

**Done 2026-11-26** ([stage2-rootfs.md](stage2-rootfs.md)). Lomiri also came up, with touch, GPU
acceleration, 120 Hz, the speaker, both cameras, the keys and charging working: much of stage 3's
goal and some of stage 4 are already met. Also done in stage 2: userdata grown to the whole partition, USB with
networking, ssh and adb together (`giuliac_dev`, development images), rescue mode off, the A/B
boot marked successful at every boot, and updates of the system image without a wipe
(`tools/update-rootfs.sh`). **Stage 2 closed 2026-11-26.**

### Stage 3: display and Lomiri

Goal: Lomiri on the panel with touch, at 120 Hz with the 60/90/120 Hz switch, with the camera
cutout set in the panel config from the start (stone release item 16). The main technical risk of
the port: Mir 1's Android platform on the AIDL `composer3` with mapper 4.0 (stone had HIDL composer
2.4); the Pixel 6a shows that the combination can work. Second risk: compressed (UBWC) buffers
giving a black screen.

Done when: Lomiri usable by touch, rotation, brightness, screen off and on.

**Started 2026-11-27** ([stage3-display-performance.md](stage3-display-performance.md)), widened
(the maintainer): the display, the performance work moved from stage 4 (thermal profiles), and
**everything in [stage6-new-phone.md](stage6-new-phone.md)**, whose "stage 6" is UTDeck's
numbering, not this port's: Turnip on the Adreno 750, UTDeck's runtime and a game measured,
dolphin-ut, the display following games (frame cap, Q-Sync), X11 with the GPU; plus two ideas to
evaluate (NTSync, an NPU upscaler). The former stage 6 below is merged into it.

### Stage 4: hardware

In stone's order, one item at a time, each with its own document section:
1. Storage (userdata, MTP later) and memory (zram).
2. Audio: speakers, earpiece, microphones, headsets over USB-C (no 3.5 mm jack to expect; check).
3. Wi-Fi (already needed in stage 2), then Bluetooth (audio, calls, reconnect).
4. SIM: calls, SMS, data, VoLTE, MMS, both slots, APNs.
5. Sensors and rotation, proximity in calls, GNSS.
6. Vibration (OnePlus' motor through the vendor's vibrator HAL), the alert slider if the phone
   has one, the IR emitter if present.
7. Cameras, flashlight, hardware video decoding.
8. Fingerprint (under the display).
9. Charging (only read, never configured: SUPERVOOC stays the vendor's), offline charging, battery
   percentage.
10. Power: deep sleep, battery life, thermal profiles.

Done when: every row of UBports' feature matrix (stone release item 9 lists the IDs) is either
working or has a recorded reason.

### Stage 5: daily use and release

stone's release list, done from the start where D4 allows: recovery, OTA (system-image channel),
UBports Installer config, devices.ubuntu-touch.io page, licences and sources, upstreaming fixes,
Waydroid (moved to stage 8 on 2026-12-09), AppArmor mediation, long-run tests (battery, no reboot).

Done when: someone else can install and update the port from published instructions.

**Started 2026-12-03** ([stage5-release.md](stage5-release.md)) for the first public alpha:
debugging features checked, and the first release build made.

### Stage 6: UTDeck and dolphin-ut on giuliac

**Merged into stage 3 on 2026-11-27** (the maintainer;
[stage3-display-performance.md](stage3-display-performance.md), Parts C to E). Kept below as first
planned.

From [stage6-new-phone.md](stage6-new-phone.md), section 7; it can start as soon as stage 3 is done
and runs beside stages 4 and 5:
1. UTDeck's stage 0 and 1 checks on the port: Turnip on the Adreno 750 over KGSL, presenting
   through `android_wlegl` with linear buffers.
2. UTDeck's runtime and app; a Direct3D 11 game measured with the overlay, compared with the Nothing
   Phone (1)'s numbers.
3. dolphin-ut on the same phone.
4. The display: the three refresh modes switched by the game's frame cap, then Q-Sync.
5. X11: Xwayland with libhybris glamor, then OpenGL inside X11 programs.

### Stage 7: sharing the changes with other devices

Started 2026-12-04 ([stage7-sharing.md](stage7-sharing.md)): the port's changes to Ubuntu Touch
itself sorted by who else they help (any device, X11 on the GPU, GKI kernels, kinds of Halium
devices, UTDeck's interfaces, this phone only), each checked against upstream's current code, with
a first order for merge requests.

### Stage 8: Waydroid

Started 2026-12-09 ([stage8-waydroid.md](stage8-waydroid.md)), moved out of stage 5's list at the
maintainer's request: Android apps in Waydroid on Halium 16, with the phone's GPU and cameras through
the host binder passthrough. On 2026-12-10 the port's own Android 16 images (LineageOS 23.2, 64-bit
only, no Google apps; `tools/waydroid/build.sh`) run on the phone: Android in a Lomiri window opened
by the Waydroid icon, on the Adreno GPU, with haptics and the IR emitter through the host's HALs (W1,
W3); Bluetooth and NFC stay Ubuntu Touch's, off in Waydroid's Android; sound out and in at Ubuntu
Touch's media volume, and the network on Wi-Fi and mobile data (W2); deep sleep with Waydroid running,
sensors, Qualcomm's hardware video codecs in the container, and location from Ubuntu Touch's GPS
through a GNSS bridge on the host (W6); 120 Hz, rotation, the cutout (W4); both cameras, video
up to 60 fps, shared with Ubuntu Touch's camera one at a time (W5); an install with one
`waydroid init` command from OTA channels (`tools/waydroid/make-ota.sh`, `INSTALL.md`), to be
published with v0.1.0-alpha.4 (W7). Next: sharing (W8). Found on the way, for stage 4's audio: PulseAudio hosts a vendor binder
service it never answers, which hangs `service list` and leaves the health HAL's updates unread.

### Stage 9: addons for other devices

Planned 2026-12-22 ([stage9-addons.md](stage9-addons.md)): the graphics paths, then Android apps, as
addons that other Ubuntu Touch 24.04-2.x devices can install, as on Droidian. Since 2026-12-22 this port
uses the first part itself: one Android image for every phone, whose hardware `waydroid-autoconfig`
(`addons/android/`) finds each time Android starts. The Android addon has an installer, tried on the
build computer only; its test on a second phone is parked. The graphics addon (`addons/graphics/`) has its
first layer, Vulkan and OpenGL drivers, which ran on the Ace 5. Its second, display libraries with
fixes for UBports' stable release, ran on the Ace 5 from memory; its installer and boot unit wait for a
phone with an untouched 24.04-2.x. The refresh rate slider for other phones is in it since 0.2.0; its
service has switched the Ace 5's panel, the slider itself has only run on the build computer. X11 on the
GPU is an option since 0.3.0 (`--x11`); its files passed their tests on the Ace 5 from memory.

### Later: the Nothing Phone (3)

When Turnip in upstream Mesa (or a branch UTDeck can pin) knows the Adreno 825, and with UBports'
`android15-6.6-halium` kernel. This port's layout and tools are meant to be reused there.

## Risks

1. **Display stack** (stage 3): Mir 1's Android platform with an AIDL composer, mapper 4.0, UBWC.
   Can cost weeks; the Pixel 6a port is the reference to read first.
2. **Module interface mismatch** (D5): the generic kernel may not load LineageOS's modules; then (b).
3. **Firmware drift**: an update of LineageOS (to 24) or of ColorOS firmware can break the port, and
   ColorOS cannot be downgraded. The phone's updates stay off; the pinned builds are archived.
4. **No working second slot** (virtual A/B): a wrong slot switch looks like a brick. Back up both
   slots' boot partitions first, and know the way back (LineageOS recovery, `fastboot flash`).
5. **One USB port**: adb, controllers and charging compete for it; network shell from stage 2.
6. **Halium 16 is young** (branch started 2026-07-15) and has few ports: bugs found here may be
   Halium's, and may need to be reported upstream.
7. **Ubuntu Touch base change**: if 26.04 becomes the only maintained line during the port, some of
   stage 3-4's work is redone on it; D1's recommendation keeps that to a root filesystem swap.
8. **Region**: the China model's bands and carrier settings may not fit the maintainer's carrier
   (D8).

## Questions for the maintainer

All answered on 2026-11-25: D1 (24.04-2.x), D3 (crDroid 12 on ColorOS 16), D4 (standard layout),
D5 (crDroid/LineageOS's kernel plus UBports' Halium commits), D7 (stone's and UTDeck's rules), D8
(Fizz, Canada), root access for stage 0's reads, and wiping userdata.

## Sources

- The phone's probe and UTDeck's needs: [stage6-new-phone.md](stage6-new-phone.md)
- stone's documents: `stone-ut/docs/feasibility.md`, `roadmap-halium14.md`, `roadmap-hardware.md`,
  `roadmap-hardware-2.md`, `roadmap-release.md`
- LineageOS for the phone: https://wiki.lineageos.org/devices/giuliac/ and its install guide;
  https://github.com/LineageOS/android_device_oneplus_giuliac,
  https://github.com/LineageOS/android_device_oneplus_sm8650-common,
  https://github.com/LineageOS/android_kernel_oneplus_sm8650,
  https://github.com/LineageOS/android_kernel_oneplus_sm8650-modules
- The Pixel 6a's Halium 16 port and its deviceinfo: https://github.com/logicalangel/ubuntu-touch-bluejay
- Ubuntu Touch 26.04: UBports Q&A 188 (2026-04-18) and 189 (2026-05-03),
  https://ubports.com/blog/ubports-news-1/ubuntu-touch-q-a-189-3997; testers' thread (June 2026),
  https://forums.ubports.com/topic/12312/looking-for-testers-ubuntu-touch-26.04-1.x-early-version
- Droidian's new display stack: https://github.com/iverbovoy/surfaceduo-droidian/issues/50
