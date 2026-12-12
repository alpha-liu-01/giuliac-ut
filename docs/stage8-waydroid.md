# Stage 8: Waydroid

Started 2026-12-09, at the maintainer's request: Waydroid gets a document of its own (it was one
line of stage 5's list in [roadmap.md](roadmap.md)). Each item gets its own dated section, as in the
other stages.

Rules (roadmap D7): nothing is written to the phone without the maintainer's OK at that moment;
hardware values stay at the vendor's. Android images are not put in this repository, and no image
with Google's apps is ever published from it (they may not be redistributed).

## Terms

- **Waydroid**: a full Android system in an LXC container on a Linux phone. Its apps show as windows
  on the Linux desktop (here Lomiri), through Wayland.
- **The Halium container**: the Android container Ubuntu Touch already runs on this phone (Halium 16,
  crDroid's vendor partitions). It runs the vendor's hardware services (HALs). Waydroid's Android is a
  second, separate Android next to it.
- **Host binder passthrough**: Waydroid's Android has its own binder devices (`anbox-binder` and the
  others), but for some services it talks to the Halium container's servicemanager instead, through
  the host's `/dev/binder` mounted in Waydroid as `/dev/host_binder`. The services that go that way
  are listed in Waydroid's `/system/etc/hostaidls.conf`. This is how Waydroid apps use the phone's
  GPU buffers and cameras without a second copy of the vendor's HALs.
- **`HALIUM_16`**: the image type `waydroid init` asks for on this phone. It computes it from the
  vendor's VNDK version (36). A Halium image is built without Mesa: Waydroid's Android uses the
  vendor's own GPU driver (Adreno), from the host's `/vendor` mounted as `/vendor_extra`.
- **LineageOS 23.2**: Android 16 QPR2, the Android version Waydroid images for Halium 16 are built
  from.

## Is it possible? (2026-12-09)

Yes, as far as anything can be known before trying it on this phone.

**On another Halium 16 phone.** The Pixel Fold port (felix, UT 24.04 on Halium 16) runs Waydroid with
Android 16. Its README (build 2026-12-06): Mali GPU acceleration, GPS for Android apps, sound that
keeps playing with the screen off, Bluetooth audio from Waydroid, sleep with the screen off. Its
maintainer reported in UBports' Telegram group that the camera works too since a libbinder fix
(below), with both the Waydroid camera and Ubuntu Touch's camera app, switching both ways. Images:
LineageOS 23.2 built from WayDroid-ATV's manifests, no Google apps, `TARGET_USE_MESA=false`, with
libbinder's host passthrough applied again (WayDroid-ATV had reverted it). It is published as an
optional install.

**Upstream.** Waydroid's own vendor tree has a `dev/lineage-23.2` branch (last pushed 2026-11-30) with
an Android 16 patch set, `base-patches-36`, by TheKit and others, that already holds:
- the host AIDL passthrough (`0014`) and the bridge to an older host servicemanager (`0018`);
- `0024`, "Harden host binder callbacks", which starts a host binder thread pool so that callbacks
  from host services (`ICameraProviderCallback` among them) are read. That is the same problem the
  Pixel Fold's camera fix solves on WayDroid-ATV images, which do not have upstream's patch set;
- `0026`, lazy host services started on lookup, and AppArmor confinement of apps when SELinux is
  off;
- `hostaidls.conf` with the gralloc allocator (`IAllocator`) and the camera provider
  (`ICameraProvider`).

**On this phone** (read on the phone, read-only, and in the kernel configuration):

| Needed | Here |
| --- | --- |
| binderfs, with binder devices for Waydroid | yes: `/dev/binderfs` with `anbox-binder`, `anbox-hwbinder`, `anbox-vndbinder` (`CONFIG_ANDROID_BINDER_DEVICES` from UBports' Halium fragment, taken in stage 1) |
| Namespaces, cgroups, memfd, ashmem, PSI | yes (`USER_NS`, `PID_NS`, `IPC_NS`, `UTS_NS`, `NET_NS`, `MEMCG`, `MEMFD_CREATE`, `ASHMEM`, `PSI`) |
| Waydroid's network (a bridge with NAT) | yes: `VETH`, `BRIDGE`, `NF_NAT`, `IP_NF_NAT`, `NETFILTER_XT_TARGET_MASQUERADE`, `TUN` |
| Image formats | `EROFS_FS`, `SQUASHFS`, `OVERLAY_FS`, `FUSE_FS`, loop devices |
| Waydroid itself | yes: UBports' `waydroid 1.6.3-0ubports1` is in the 24.04 root filesystem. Its `lxc.py` already mounts the host's `/dev/binder` as `/dev/host_binder`, `/dev/hwbinder` as `/dev/host_hwbinder`, and `/vendor` as `/vendor_extra` |
| The host services the passthrough uses | yes: the vendor declares `android.hardware.graphics.allocator` (AIDL, `IAllocator/default`), `android.hardware.camera.provider` (AIDL version 2, `ICameraProvider/vendor_qti/0`) and `android.hardware.graphics.composer3` |
| The GPU driver | Adreno (`ro.hardware.egl` `adreno`, OpenGL ES 3.2), from the same Android 16 vendor partition as the images would be |
| Images | **missing**: `waydroid init` asks for `HALIUM_16` (VNDK 36), and Waydroid's image server has vendor images for `HALIUM_11` to `HALIUM_13` only (`ota.waydro.id`, checked 2026-12-09: `HALIUM_14` to `HALIUM_16` are not found) |

So the host side is in place, and what is missing is images: LineageOS 23.2 for Waydroid, built for a
Halium host. Nothing Waydroid needs is turned off in the kernel.

Not known yet, only by trying: whether Waydroid's Wayland windows work well with this port's Mir 1.8.3
and its patches (opaque buffers, landscape, 120 Hz), and whether the QTI camera provider lets two
camera services (Halium's and Waydroid's) hold it at once.

## The other features, one by one

What each needs, what is known from elsewhere, and how hard it looks here. "Felix" is the Pixel Fold
port.

| Feature | How it works in Waydroid on Halium | Known elsewhere | Here |
| --- | --- | --- | --- |
| Start, apps, touch | LXC container; windows and input through Wayland to Lomiri | works on felix; Waydroid has run on Ubuntu Touch since 20.04 | likely; Waydroid's windows are a new kind of Wayland client for this port's Mir patches |
| GPU (OpenGL ES, Vulkan) | the vendor's Adreno libraries from `/vendor_extra`, buffers from the host's allocator over `/dev/host_binder` | felix: Mali, accelerated | likely: same Android version on both sides. Vulkan through the vendor's driver to check |
| Display output | Waydroid's hwcomposer turns Android's layers into Wayland surfaces | felix needed a hwcomposer patch (window geometry kept at the display size) | to check: refresh rate (60/90/120 Hz), the camera cutout, rotation |
| Sound | Android's audio goes to PulseAudio through its socket | felix: works, needed a PulseAudio drop-in so PulseAudio accepts the Android audio service | likely; this port's PulseAudio has its own droid modules (stage 4) to keep working |
| Network | `waydroid-net.sh`: a bridge, dnsmasq for the container, NAT with iptables | standard Waydroid | likely; check beside NetworkManager's dnsmasq and the port's MMS routes |
| Camera | the host's camera provider over `/dev/host_binder`; upstream's `0024` reads its callbacks | felix: works, with a small service that hands the provider to Ubuntu Touch or Waydroid, one at a time | the hardest part: a switching service for the QTI provider, unless it takes two clients |
| GPS | location from the host | felix: works | likely |
| Sensors, vibration | Waydroid's own HALs, or the host's | not stated for felix | to check |
| Video decoding and encoding | Codec2 from the vendor (`media_profiles` and `ccodec` read from the host by Waydroid) | not stated | to check: the vendor's Codec2 service is not in `hostaidls.conf` |
| Suspend with Waydroid running | the container freezes with the session | felix: sleep with the screen off, sound keeps playing | to check against this port's deep sleep (stage 4) |
| Phone calls, SMS, mobile data | not in Waydroid: Ubuntu Touch keeps them; apps get network through the bridge | | as everywhere |
| Google Play, Play services | not in any image built here | felix: the user's own choice, with Magisk | not published by this port |

## Images

Two ways, not exclusive:

1. **The Pixel Fold port's public images** (LineageOS 23.2, no Google apps, about 1.5 GB, built for a
   Halium 16 host without Mesa). Their patches are not specific to the Pixel Fold apart from the
   camera switching, which lives in that port's root filesystem, not in the images. A quick way to
   learn whether Waydroid starts and draws on this phone before spending a day on a build.
2. **Our own build** from Waydroid's `dev/lineage-23.2` branch (upstream's `base-patches-36`), the
   `lineage_waydroid_arm64` target, `userdebug`, `TARGET_USE_MESA=false`, no Google apps. The felix
   build scripts (`tools/waydroid-a16/` in that repository) show the steps. A LineageOS tree with its
   build output needs roughly 300 GB and several hours on this computer; this computer has 215 GB free
   on 2026-12-09, so the build needs space first.

Chosen: the second way, on the build computer's second drive. Since 2026-12-10 the product is
`lineage_waydroid_arm64_only`, not `lineage_waydroid_arm64`: this phone's CPU has no 32-bit ARM (W1).

## Roadmap

Each step ends with a dated section here. A step that writes to the phone waits for the maintainer's
OK.

- **W0. Feasibility** (this section, 2026-12-09): done, by reading. Images are the missing part.
- **W1. First start.** Copy the images to the phone, `waydroid init` with them, start a session.
  Check: the container starts, Android's UI shows in a Lomiri window, touch works, the GPU is used
  (Adreno, not software), the journal and kernel log stay clean (no GPU page faults). Undo:
  `waydroid` data in `/var/lib/waydroid` and `~/.local/share/waydroid`, and the images.
  **Done on 2026-12-10, with our own images** (W3 came first): see "W1: first start on the phone"
  and "W1 made permanent, and haptics".
- **W2. Sound and network.** Android's sound through PulseAudio (with felix's drop-in if needed); apps
  online through Wi-Fi and mobile data; no change to Ubuntu Touch's own networking or MMS.
- **W3. Our own images.** Make space, build from upstream's branch, compare with felix's images on the
  same checks. From here on the port's images are the reference. **Done on 2026-12-10**, without the
  comparison with felix's images, which W1 made unnecessary: `tools/waydroid/build.sh`, the 64-bit
  only product, five patches of ours.
- **W4. Display.** The refresh rate (the panel's 120 Hz), rotation and the camera cutout; Android apps
  next to Lomiri's own apps, and next to UTDeck's games (the GPU and memory shared, and the "game in
  front" service of stage 3).
- **W5. Camera.** Find out whether the QTI provider serves two camera services. If not, a small
  switching service as felix's, so that Ubuntu Touch's camera app and Waydroid apps each get the
  cameras while they are open.
- **W6. The rest of the hardware.** GPS, sensors, vibration, video decoding and encoding, Bluetooth
  audio from Waydroid, suspend with Waydroid running and deep sleep afterwards. Vibration and the IR
  emitter done on 2026-12-10, through the host's AIDL HALs.
- **W7. An optional install.** Not in the release images (they would grow by about 1.5 GB): a script,
  as felix's `felix-waydroid-setup`, that downloads the images, checks them and runs `waydroid init`;
  a section in `INSTALL.md`; the images published next to a release, without Google's apps.
- **W8. Sharing.** What the port changes for Waydroid, sorted as in stage 7: anything general to
  UBports' `waydroid` package or to upstream Waydroid.

## Decisions for the maintainer

1. **W1 with the Pixel Fold port's images first**, or straight to our own build (W3)?
   Recommendation: felix's images first. They answer "does it start and draw here" in an hour, and
   their build has the same patches our own would. **Settled on 2026-12-09: our own build**, at the
   maintainer's choice.
2. **Disk space for the build** (W3): about 300 GB on the build computer. **Settled on 2026-12-09:**
   the build computer's second drive, which already held a LineageOS 23.2 tree.
3. **Google's apps**: never in published images (recommended as a rule). Whether a user adds them is
   their own business, as on felix.

## Sources

- The Pixel Fold port: [sandrrei/ubuntu-touch-pixel-fold](https://github.com/sandrrei/ubuntu-touch-pixel-fold)
  (`README.md`, `tools/waydroid-a16/`), and its
  [XDA thread](https://xdaforums.com/t/wip-os-ubuntu-touch-24-04-waydroid-android-16-for-google-pixel-fold-felix-built-with-ai-assistance.4811353/).
- Its camera report, in UBports' Telegram group (pasted by the maintainer on 2026-12-09), and the
  patch it names, `0003-libbinder-start-host-thread-pool-for-host-callbacks.patch`.
- Waydroid's vendor tree, branch `dev/lineage-23.2`:
  [waydroid/android_vendor_waydroid](https://github.com/waydroid/android_vendor_waydroid/tree/dev/lineage-23.2)
  (`hostaidls.conf`, `waydroid-patches/base-patches-36/`).
- [WayDroid-ATV/waydroid-builds](https://github.com/WayDroid-ATV/waydroid-builds): its LineageOS 23.2
  release of 2026-07-17 has no arm64 images.
- Another Ubuntu Touch port that mounts the host's binder for Waydroid:
  [manutdsnake/ubuntu-touch-xiaomi-cepheus](https://github.com/manutdsnake/ubuntu-touch-xiaomi-cepheus)
  (`overlay/system/usr/lib/waydroid/tools/helpers/lxc.py`).
- UBports forum, on `HALIUM_13` images and newer Halium devices:
  [forums.ubports.com/post/85151](https://forums.ubports.com/post/85151).

## W3 first: our own images (2026-12-09)

The maintainer: skip the Pixel Fold port's images and build our own. Disk space is not a problem:
the secondary drive (`/run/media/alpha/YMTC`, btrfs, 1.1 TB free) already holds a LineageOS 23.2
checkout from the maintainer's Chromebook builds. So W1 (the first start) will use our own images, and
decision 1 and 2 above are settled.

### The tree

- **Not the maintainer's checkout itself.** `lineage-23.2/` is the maintainer's working tree for
  `gru`, `kukui` and `trogdor` (its own local manifest, `gru.xml`, and 234 GB of build output).
  Waydroid's patch script commits into `frameworks/native` and other projects, so it gets a tree of
  its own.
- **A copy-on-write copy**, `waydroid-23.2/`, beside it: everything but `out/`, copied with
  `cp -a --reflink=always` (54 s, about 3 GB of metadata; the data is shared until it changes). The
  checkout's `.git` links are relative (`../../.repo/projects/...`), so the copy is a separate tree;
  checked: `git rev-parse --absolute-git-dir` in the copy points into the copy. The maintainer's
  tree was only read.
- **In the copy only:** `gru.xml` removed; Waydroid's three manifest fragments (`manifests-36`:
  remotes, the 11 projects Waydroid replaces, and its own projects) from its vendor tree at
  `d671dd12` (branch `dev/lineage-23.2`, 2026-11-30), after checking that all 11 replaced projects
  exist in LineageOS's manifest; and `03-giuliac-no-google.xml`, which removes Google's apps, Google's
  TV apps and Widevine, so they are not even fetched. Every project reset and cleaned
  (`git reset --hard`, `git clean -fdx`) before the sync.
- `repo sync` to the current `lineage-23.2` and Waydroid's projects, log `waydroid-23.2-sync.log` on
  that drive.

### The build

`tools/waydroid/build.sh` (`setup`, `sync`, `build`) holds the steps, so the build can be repeated in
a fresh tree: Waydroid's patches applied once (`apply-waydroid-patches`, recorded in
`.waydroid-patches-applied`), then `lunch lineage_waydroid_arm64-<release>-userdebug` with
`TARGET_USE_MESA=false`, `ANDROID_USE_GAPPS=false`, `ANDROID_USE_WIDEVINE=false`, and
`make systemimage vendorimage`. The images go to `out/waydroid-images/` with `SHA256SUMS` (not in
git). The Pixel Fold port also needed `ALLOW_MISSING_DEPENDENCIES=true` for minigbm's Mesa wrapper
without Mesa; it is left out here until the build shows it is needed, since it can hide real
missing modules.

Upstream's arm64 product sets a Pixel Tablet build fingerprint "for GApps"
(`BUILD_FINGERPRINT := google/tangorpro/...`). It stays as upstream has it for now; whether a
published image should carry another device's fingerprint is a question for W7.

### The sync

Three runs (logs `waydroid-23.2-sync.log`, `-sync2.log`, `-sync3.log` on that drive):
1. Everything fetched (4 min), then `repo` stopped on two kinds of leftovers from the copied checkout:
   - **25 projects whose source repository changed:** Waydroid's replacements (`external/libdrm`,
     `external/mesa3d`, `external/minigbm`, `prebuilts/vndk/v34` and the others) and projects LineageOS
     has forked since the checkout was made (`external/aac`, `system/keymint`, `packages/modules/Telephony`
     and others, "Forks for 2026-12 ASB"). Their old git directories still pointed at the old object
     store ("hooks is different").
   - **Projects no longer in the manifest** with changes in them, which `repo` will not delete.
2. The 25 projects removed in the copy (git directory and worktree; the new data was already
   fetched), and `external/minigbm-upstream`; synced again; stopped on
   `external/drm_hwcomposer-upstream`.
3. All the copy's old projects compared with the manifest (`.repo/project.list` against `repo list`):
   seven leftovers, six from `gru.xml` (`device/mainline/common`, `hardware/mainline/common`,
   `external/mesa`, `external/minigbm-upstream`, `external/drm_hwcomposer-upstream`,
   `external/linux-firmware-mainline`) and AOSP's `external/gmmlib`, which Waydroid replaces with
   `vendor/intel/gmmlib`. Removed in the copy; the third sync finished cleanly.

Every removal was a literal path inside `waydroid-23.2/`; the maintainer's `lineage-23.2/` was
checked afterwards and still has its projects.

The synced tree: LineageOS 23.2 at the 2026-12 security patch (manifest `34807ee`, 2026-12-02), release
`bp4a`; Waydroid's vendor tree at the pinned `d671dd12`; `device/waydroid/waydroid` `3d278f5`
(2026-11-06), `hardware/waydroid` `2341e57` (2026-12-04), `vendor/extra/init` `8d1d42c`
(2026-09-08). No `vendor/gapps`, `vendor/gapps_tv` or Widevine.

### Waydroid's patches: one conflict

The first `build` run stopped in Waydroid's patch script (25 s; log `waydroid-23.2-build.log`): every
patch applied except `system/core` 0020, "ashmem: Fallback to old method for checking memfd when
EPERM" (SupeChicken666, 2026-03-01). A security fix (b/498720726; corrected on 2026-12-10, it came with LineageOS's merge of 2026-08-19, not the December update) added a seals check to
`is_memfd_fd()` in `libcutils/ashmem-dev.cpp`, right after the `readlink` that patch changes, so its
context no longer matched.

Rebased, in `tools/waydroid/patches/base-patches-36/system/core/` (author and date kept, the reason in
the message). The original returned `has_memfd_support()` at once when `readlink` of
`/proc/self/fd/N` fails with EPERM, which on the new code would also skip the security fix's seals
check. The rebased one skips only the `/memfd:` name test (with memfd support) and lets the seals
check decide: only a memfd has seals (`F_GET_SEALS` fails on anything else), so an fd that is not a
memfd is still refused. Only Waydroid's 0011 and 0019 also touch that file, both before 0020, so the
rebased patch applies in its place in a fresh tree; `build.sh` copies it over Waydroid's before
`apply-waydroid-patches`. In this tree the script had applied the rest and skipped 0020, so the
rebased commit went on top of `system/core` by hand and `.waydroid-patches-applied` was written.

### Without Mesa: minigbm's wrapper

The second `build` run stopped in Kati (2.5 min; log `waydroid-23.2-build2.log`):
`libgbm_mesa_wrapper` (`external/minigbm/gbm_mesa_driver/Android.mk`) needs `libgbm_mesa`, which does
not exist with `TARGET_USE_MESA=false`. The Pixel Fold port allowed every missing dependency
(`ALLOW_MISSING_DEPENDENCIES=true`) for it. Here the module is defined only with Mesa instead, since
Waydroid's `device.mk` installs it only then: `tools/waydroid/patches/giuliac/external_minigbm/0001`,
one `ifneq ($(TARGET_USE_MESA),false)` around the makefile. Any other missing module still stops
the build. `build.sh` applies the patches in `tools/waydroid/patches/giuliac/` once each, after
Waydroid's (recorded in `.giuliac-patches-applied/`).

### The images (2026-12-10)

The third `build` run finished in 66 minutes (Soong and Ninja, 190,840 steps; log
`waydroid-23.2-build3.log`). `build.sh` copied the images to `out/waydroid-images/`:

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` (EROFS, read-only compressed file system) | 1,361,817,600 bytes | `ee3940119ec1eab4f09cc20aecfacc7e7a540e06dbe4defa1518c65b4abbe564` |
| `vendor.img` (ext4) | 149,463,040 bytes | `e869f3eeddbefe9e15b30e152c64b3fe0fee37d61b6b69ff16843ab072b957eb` |

Checked in the build output (`out/target/product/waydroid_arm64/`), before any test on the phone:

- Android 16 (SDK 36.1), LineageOS 23.2, security patch level 2026-12-01, `userdebug`.
- No Google apps, no Widevine, no Mesa: no such file in `system/` or `vendor/`. The graphics driver
  is meant to come from the host's `/vendor` through `/vendor_extra` (`vendor/build.prop` imports
  `/vendor_extra/build.prop`).
- `system/etc/hostaidls.conf` passes three host services through `/dev/host_binder`: the camera
  provider (`ICameraProvider`), the gralloc allocator (`IAllocator`), and the vendor's Codec2 stores
  (`IComponentStore/default*`, the hardware video decoders and encoders) but not Android's own
  software store.
- The build fingerprint (`ro.build.fingerprint`) is the Pixel Tablet's
  (`google/tangorpro/tangorpro:16/...`), as Waydroid's tree sets it for apps that check the device.
  Whether published images keep it is a decision for W7.

Since W3 came first, W1 starts with these images instead of the Pixel Fold port's.

## W1: first start on the phone (2026-12-10)

### Setup

- **Images:** pushed with `adb` (1.5 GB in 30 s), checked against `SHA256SUMS` on the phone, then
  moved as root into `/var/lib/waydroid/images/`. That folder is on the data partition (Ubuntu
  Touch's writable path `/system-data/var/lib/waydroid`), so the move did not copy them a second time.
- **Why `waydroid init` needed help:** UBports' Waydroid 1.6.3 takes local images only from
  `/etc/waydroid-extra/images` or `/usr/share/waydroid-extra/images`. Both are on the read-only system
  image here, and neither exists. With any other folder (`-i`), `init` asks Waydroid's download
  server for images, and that server has none for Halium 16.
- **The workaround:** `waydroid init` ran once through a 12-line Python wrapper, copied to the phone's
  `/tmp`. It adds `/var/lib/waydroid/images` to that list in memory, then calls Waydroid's own `main()`.
  No file of the system image changed.
- **What `init` recorded:**
  - `vendor_type = HALIUM_16`, from the host's `ro.vendor.build.version.sdk` = 36, since
    `ro.vndk.version` is empty on Android 16.
  - `arch = arm64_only`.
  - `system_ota = None` and `images_path = /var/lib/waydroid/images`.
- **Why the workaround lasts:** after `init`, Waydroid reads the image folder only to mount the
  images. The container service's `waydroid upgrade -o` is offline and does not download. A plain
  `waydroid upgrade` would try a download and fail; W7's install script has to settle this, for
  example with a `waydroid-extra` path in the root file system.
- **What Waydroid set up by itself:**
  - The LXC configuration maps the host's `/dev/binder` to `/dev/host_binder` and `/vendor` to
    `/vendor_extra`.
  - It writes a host service list declaring the camera provider (`ICameraProvider/vendor_qti/0`).
  - It sets the props `ro.hardware.gralloc=android`, `ro.hardware.egl=adreno` and
    `ro.hardware.vulkan=adreno`.
  - It overrides the image's Pixel Tablet fingerprint with the phone's own OnePlus fingerprint and
    model. So the fingerprint question of W7 is decided on the phone, not in the image.
- **No gralloc5 here:** the host's graphics stack is an AIDL allocator with a HIDL mapper 4.0
  (`android.hardware.graphics.mapper@4.0-impl-qti-display.so`), not the gralloc5 pair of newer
  devices. Waydroid's host service list declares gralloc only when the host has gralloc5, so the
  allocator is not declared on this phone. Whether Android in the container still finds the
  allocator and the mapper is a W1 check.

### First start: no 32-bit ARM

The session started from `adb` as a transient user unit inside the Lomiri session (`systemd-run
--user`). Android's init ran for one second, then shut down:

```
init: cannot execv('/vendor/bin/boringssl_self_test32'). ...: Exec format error
init: Service boringssl_self_test32_vendor has 'reboot_on_failure' option and failed, shutting down system.
```

This phone's CPU (Oryon cores) has no AArch32, so it cannot run 32-bit ARM programs, and Waydroid's
tools had already noticed that (`arch = arm64_only`). The `lineage_waydroid_arm64` product builds
Android with 32-bit libraries and a 64+32-bit zygote. The phone's own Android container kept
running, and the session and container were stopped cleanly.

The fix is in the build, not on the phone: Waydroid's tree has a 64-bit only product,
`lineage_waydroid_arm64_only` (`core_64_bit_only.mk`, no second architecture). `build.sh` now builds
that by default (`WAYDROID_DEVICE`).

### The 64-bit only build

The first `lineage_waydroid_arm64_only` build stopped in Kati (1.5 min; log `waydroid-23.2-build4.log`):
`device.mk` lists `android.hardware.camera.provider@2.7-external-service` (the provider for USB
cameras through V4L2), and AOSP builds that service for the 32-bit ABI only
(`compile_multilib: "32"`), so a product without a 32-bit ABI has no such module. Our patch
`tools/waydroid/patches/giuliac/hardware_interfaces/0001` sets `prefer32` instead: the same 32-bit
binary where there is a 32-bit ABI, a 64-bit one otherwise. It is general to Waydroid's 64-bit only
products, not to this phone (W8).

The second `lineage_waydroid_arm64_only` build finished in 3 minutes (log `waydroid-23.2-build5.log`;
most of the first product's build was reused):

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` | 1,239,523,328 bytes | `5194b7f6052e9d2607657d348539665de91f6f604572e4f5bb18a2a1802325d7` |
| `vendor.img` | 110,686,208 bytes | `e178d9be2bd1197c4563d7c38ee4d0a90d82836f5f1c685ce4e7d838b95212ee` |

These replace the images of "The images (2026-12-10)" above. No `system/lib`; `ro.product.cpu.abilist32`
is empty and `ro.zygote=zygote64`, so the 32-bit self-test is still defined but never started (only
`init.boringssl.zygote64_32.rc` starts it). The USB camera service is a 64-bit program. `vendor/lib`
holds only Waydroid's link for MediaTek's PowerVR library and an empty `egl` folder.

### Graphics, IR, and the first screen

The 64-bit only images were copied over the first ones (same checks: hashes on the phone, moved
as root). Each start below is a new session; the changes are files in Waydroid's own overlay folder,
`/var/lib/waydroid/overlay/`, which Waydroid mounts above the images (`vendor/` above the vendor image,
the rest above the system image), so nothing was rebuilt.

1. **SurfaceFlinger crashed in a loop**: `Failed to create a valid texture`, from Skia's
   `Could not create EGL image, err = (0x3002)`, after `Gralloc4: mapper 4.x is not supported`.
   The image declares the HIDL mapper 4.0 as passthrough, but passthrough HALs are loaded from the
   container's own `/vendor/lib64/hw`, and `base-patches-36` has no libhidl patch adding
   `/vendor_extra` there (older Waydroid patch sets had one). So libui used the image's mapper 2.0 on
   buffers from the host's Qualcomm allocator, and Adreno could not use them.
   Overlay: `vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-qti-display.so`, a link to
   `/vendor_extra/lib64/hw/` (Waydroid's tree does the same for MediaTek's `mapper.mediatek.so`).
2. **A VINTF fragment declaring the mapper again** broke the whole device manifest (`Conflicting
   FqInstance: @4.0::IMapper/default`), so every HAL failed to register and init stopped at the
   fourth keystore2 crash. Removed.
3. **SurfaceFlinger waited forever** for `android.hardware.graphics.allocator@4.0::IAllocator/default`.
   libui's `Gralloc4Allocator` asks for the HIDL allocator 4.0 first, and the image's
   `vendor/etc/vintf/manifest.xml` declares one over hwbinder (`@2.0` and `@4.0`), but this phone's
   allocator is AIDL only, so nothing ever serves the HIDL one. Overlay: that `manifest.xml` without
   the `@4.0::IAllocator` line, and a fragment declaring the AIDL allocator
   (`android.hardware.graphics.allocator` `IAllocator/default`), which libui then takes through
   `/dev/host_binder`. Waydroid's tools write that declaration only on hosts with gralloc5.
4. **system_server crashed every 5 seconds**: `FEATURE_CONSUMER_IR present, but no IR HAL loaded!`
   Waydroid copies the host's `android.hardware.consumerir.xml` (and NFC's) into the container on
   purpose, but nothing reached the host's IR HAL, which is AIDL here
   (`android.hardware.ir.IConsumerIr/default`). Overlay: `system/etc/hostaidls.conf` with
   `android.hardware.ir.IConsumerIr` added, and the same fragment declaring `android.hardware.ir`
   `IConsumerIr/default`.
5. **Android booted, then froze**: with no Waydroid window open, Waydroid freezes the container
   (`suspend_action = freeze`), and `lxc-attach` then hangs. `waydroid show-full-ui` (as a transient
   user unit) opened the window and the container ran again.

Result, about 2 minutes after the session started: `sys.boot_completed=1`; system_server, SystemUI
and the launcher running; display 1264x2652 at 560 dpi; SurfaceFlinger's renderer
`Qualcomm, Adreno (TM) 750, OpenGL ES 3.2 V@0762.41` (the vendor's driver, not software); no GPU page
fault in the kernel log. A screenshot from inside Android (`screencap`) shows LineageOS's setup
wizard ("Welcome to LineageOS").

Left for later:

- `com.android.bluetooth` crashes in a loop (`Unable to get a Bluetooth service after 500ms`): the
  image has no Bluetooth HAL that works here. W6, or turn Bluetooth off in Waydroid's Android.
- `service list` in the phone's own Android container hung for minutes while Waydroid ran; a single
  `service check` answered at once. Not yet known whether Waydroid causes it.
- The overlay files are a test. Where each belongs for good: the mapper link and the manifest without
  the HIDL allocator 4.0 in the image (our build, for a Halium host without Mesa); the AIDL allocator
  and IR declarations in Waydroid's host manifest, written by UBports' `waydroid` package (W8).

### No window: what `show-full-ui` asks of Android

The maintainer saw no Waydroid window on the phone, and the Waydroid icon in the app drawer closed
at once. Each tap runs `waydroid show-full-ui` (the icon's `Exec`), which logged
`Failed with code: -1` twice and exited; Lomiri then dropped the "app", since its process had ended.

- **Not the interface names.** Patch 0016 (July 2026) added a `frameworks/waydroid` project whose
  interfaces are named `id.waydro.waydroid.*`, while the host tools use `lineageos.waydroid.*`, and a
  patch keeping the old names was built and tried. It changed nothing and was withdrawn: the service
  that answers is lineage-sdk's `org.lineageos.platform.internal.WayDroidService`, which keeps the
  old names; `id.waydro.server.WayDroidService` fails to load at boot (`BOOT FAILURE ... Failed to
  create service`), harmlessly.
- **What fails.** A probe calling each method from the host as the session user (a script in the
  phone's `/tmp`): `getprop`, `setprop`, `settingsGetString` and `settingsPutString` work. The two
  failures are `IStatusBarService.expand()` and `collapse()`, the "refresh display contents" hack at
  the end of `show-full-ui`: Android refuses them (`EX_SECURITY`), as the phone's uid has no
  permission to expand the status bar.
- **What Android expects instead.** lineage-sdk's `IPlatform` on Waydroid's branch appends
  `showApp(String)` (transaction 14) and `showFullUI()` (15). `showFullUI()` wakes Android's display
  first, then sets `waydroid.active_apps` to `Waydroid`. No host tool calls them yet: not UBports'
  1.6.3 (branches `ubports/24.04-2.x` and `ubports/latest`, nor TheKit's personal branches), not
  upstream `main`.
- **Lomiri's side is ready.** The installed qtmir (0.7.2, built 2026-09-02) has UBports' commits of
  2026-08-28 for the Waydroid compositor: its connections are authorized without an application of
  their own, and each binds to the app its first surface names (`Waydroid` for the full UI).
- **The compositor.** `hardware/waydroid`'s hwcomposer created its full-UI window at session start
  (`creating toplevel task=0 app=Waydroid`) and at once turned Android's screen off, as the window
  had not been shown on a screen yet (`host visibility/engagement changed`). A window counts as
  shown once Lomiri sends it `wl_surface.enter` and it is not suspended.
- **`showFullUI()` from the host** (transaction 15, a probe in `/tmp`) returned without an
  exception; afterwards Android is awake (`mWakefulness=Awake`, display `ON`, SurfaceFlinger power
  mode `On`) and `waydroid.active_apps` is `Waydroid`, but the compositor logged nothing new.
- **The missing frame.** The compositor's state dump (`setprop waydroid.dump_hal 1`, printed at the
  next frame) never printed: the compositor had not been called for a single frame since
  `show-full-ui`, and had no window (`windows=0`). It creates the full-UI window only inside a frame,
  and the setup wizard is static, so nothing changed on Android's screen to make SurfaceFlinger
  present one. `show-full-ui`'s status bar hack is what would have produced that frame, and Android
  refuses it. One forced repaint (`service call SurfaceFlinger 1004` inside the container) was
  enough: `creating toplevel task=0 app=Waydroid`, `turning Android screen on`, and in Lomiri's log
  `Mir buffer is gl:Texture (new)` with a launcher icon for the window.

**W1 result (2026-12-10):** the maintainer saw the Waydroid window in Lomiri, went through
LineageOS's setup wizard by touch, and reached Android's launcher. Android 16 runs with the phone's
Adreno 750 and the host's gralloc, in a Lomiri window.

What W1 leaves to make permanent (each was a test on the phone, or a step by hand):

1. **The first frame**, so that the Waydroid icon works without help: in the image, a host request
   for the full UI (`waydroid.active_apps` set to `Waydroid`, as UBports' 1.6.3 does) should wake
   Android's display and make SurfaceFlinger present a frame, as `showFullUI()` intends. Or the host
   tools call `showFullUI()` (W8).
2. **The graphics stack** (overlay today): the link to the host's mapper 4.0 and the vendor manifest
   without the HIDL allocator 4.0, in our image; the AIDL allocator declaration in Waydroid's host
   manifest.
3. **The IR emitter** (overlay today): `IConsumerIr` in `hostaidls.conf` and its declaration.
4. **`waydroid init`** without the `/tmp` wrapper: a `waydroid-extra` image path (W7).
5. **Bluetooth** in Waydroid's Android crashes in a loop (W6).

## W1 made permanent, and haptics (2026-12-10)

The maintainer asked for items 1 to 3 above in the image, and noted that Waydroid had no haptic
feedback. Android in the container had no vibrator at all: the image has no vibrator HAL of its
own, while the host has Qualcomm's AIDL vibrator (`android.hardware.vibrator.IVibrator/default`,
version 2, `vendor.qti.hardware.vibrator.service`), which can be passed through like the IR
emitter.

Three patches of ours, in `tools/waydroid/patches/giuliac/`:

- **`lineage-sdk/0001`, the first frame.** `WayDroidService` asks SurfaceFlinger for one composite
  (transaction 1004, as `service call SurfaceFlinger 1004`, allowed for the system uid the host's
  calls run as) after `showFullUI()`, and treats a host `setprop` of `waydroid.active_apps` to
  anything but `none` like `showFullUI()` (wake the display, then the composite). So UBports' stock
  `show-full-ui`, and the Waydroid icon, get their window; `waydroid app launch` too.
- **`device_waydroid_waydroid/0001`, two build switches.** Without them the image is as before.
  - `WAYDROID_HOST_QTI_GRALLOC4=true`: the vendor image links
    `lib64/hw/android.hardware.graphics.mapper@4.0-impl-qti-display.so` to `/vendor_extra`;
    declares the host's AIDL allocator (`manifest_host_aidl_allocator.xml`); and leaves out the
    HIDL allocator 4.0, which moved from `manifest.xml` to its own fragment, declared otherwise.
  - `WAYDROID_HOST_AIDL_HALS="ir vibrator"`: declares the host's `IConsumerIr/default` and
    `IVibrator/default` (version 2).
- **`vendor_extra/0001`**, `hostaidls.conf`: `android.hardware.ir.IConsumerIr` and
  `android.hardware.vibrator.IVibrator`. Only services the image declares are looked up on the host,
  so the lines change nothing on other images.

`build.sh` sets both switches for this phone. One caution for later: if UBports' `waydroid` package
starts declaring the AIDL allocator itself for gralloc4 hosts (it does so only for gralloc5 today),
its generated `manifest_host.xml` and our fragment would declare it twice, and a VINTF conflict
stops every HAL (seen in W1). Then the switch goes off.

The build (9 minutes, log `waydroid-23.2-build7.log`):

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` | 1,239,527,424 bytes | `e7002d1ba72e5ebe17574d8d3b2f6c29fcd913d4aa6a91319d4cfd75916d14bd` |
| `vendor.img` | 110,710,784 bytes | `4409b125b5ea1ff60add7542814604330010c61ae78ef9452101bbba4d6963d7` |

On the phone, the W1 overlay files were removed (`/var/lib/waydroid/overlay` holds only Waydroid's
empty `vendor/` again), the images replaced, and a new session started. Android booted in about
15 seconds. Then `waydroid show-full-ui` alone, as the icon runs it:

- The window came at once: `creating toplevel task=0 app=Waydroid` and `turning Android screen on`
  in the compositor, `Mir buffer is gl:Texture (new)` in Lomiri's log, with no help. The two
  `Failed with code: -1` lines of the status bar hack remain, harmlessly.
- `dumpsys vibrator_manager`: one vibrator (`vibratorIds = [0]`) with the host's capabilities
  (`ON_CALLBACK, PERFORM_CALLBACK, COMPOSE_EFFECTS, AMPLITUDE_CONTROL, EXTERNAL_CONTROL`).
- `ConsumerIrService` starts (the host's `IConsumerIr` through `host_binder`); no VINTF error; no
  crash but Bluetooth's.

The maintainer confirmed on the phone, the same day: the Waydroid icon opens the window, and
Android has haptic feedback (keyboard, long presses).

## W1 leftovers: Bluetooth, NFC, and the `service list` hang (2026-12-10)

### The `service list` hang is not Waydroid's

With Waydroid stopped (the phone just rebooted, no session),
`sudo lxc-attach -n android --elevated-privileges=LSM -- /system/bin/service list` in the phone's own
Android container stopped three times out of three after the same four lines, until `timeout 60`
ended it. `service list` asks every registered service for its interface name, one at a time;
`dumpsys -l`, which only lists the names, showed the fifth:
`android.hardware.bluetooth.audio.IBluetoothAudioProviderFactory/default`.

The kernel's binder log (`/dev/binderfs/binder_logs/transactions`) while a fresh `service list`
waited: its call (code `5f4e5446`, `_NTF`, "what is your interface") went to PID 5525,
**PulseAudio**, and stayed there, next to the calls of the runs killed before. PulseAudio loads the
vendor's audio HAL (`audio.primary.pineapple.so`) in its own process through libhybris (stage 4,
recording); that HAL loads Qualcomm's Bluetooth audio code
(`android.hardware.bluetooth.audio-impl-qti.so` and its sessions), which registers the service from
inside PulseAudio. Neither of PulseAudio's two binder threads on `/dev/binder` is a looper
(`binder_logs/state`: `l 00`, `requested threads: 0+0/15`), so nothing in PulseAudio ever reads a
call to it. The vendor's own `android.hardware.audio.service` does not run on Ubuntu Touch.

A second effect of the same thing: the battery health HAL (`android.hardware.health-service.qti`)
sends PulseAudio one-way battery updates (the HAL subscribed, for its speaker protection), and none
is read. 86 were queued 50 minutes after boot, 92 six minutes later (240 bytes each, the oldest 20
minutes old, so about 4.5 a minute). One-way calls share a fixed part of PulseAudio's binder buffer
(half of its mapping, about 0.5 MB), so at that rate it should be full within hours; the health HAL's
updates to PulseAudio would then fail, and the kernel log would say so. Not seen yet (no binder
message in `dmesg` at 51 minutes).

So: not Waydroid, and not new. Sound, calls and Bluetooth audio work (stage 4); what hangs is any
tool that calls every service (`service list`, plain `dumpsys`, a bug report). It is a stage 4 audio
item: give PulseAudio a binder thread for the services the HAL registers (a small PulseAudio module
or a change to UBports' droid modules), after a long uptime check of the kernel log for full
buffers. Other Ubuntu Touch phones whose audio HAL registers binder services would have the same.

### Bluetooth off in Waydroid's Android

The image declares Bluetooth because it takes AOSP's `handheld_core_hardware.xml`
(`<feature name="android.hardware.bluetooth" />`); with the feature, system_server starts its
Bluetooth service, Android's Bluetooth stack looks for the simulated Bluetooth HCI, and crashes in a
loop (`Unable to get a Bluetooth service after 500ms`, from `hci_backend_hidl.cc`). Bluetooth is
Ubuntu Touch's (BlueZ).

`device_waydroid_waydroid/0002`, switch `WAYDROID_NO_BLUETOOTH=true` (`build.sh` sets it): a vendor
feature file, `unavailable_bluetooth.xml`, with `<unavailable-feature>` for
`android.hardware.bluetooth` and `bluetooth_le`; Android removes such features after it has read
every feature file. The simulated HCI is neither built nor declared (its entry moved from
`manifest.xml` to a fragment, declared only without the switch).

Build 8 (16 minutes, log `waydroid-23.2-build8.log`) on the phone, with the maintainer's OK (images
pushed to `/tmp`, checked, moved as root, then owned by root with mode 644): system_server logged
`No Bluetooth Service (Bluetooth Hardware Not Present)`; no Bluetooth feature or process; the crash
log empty. Left: one `BluetoothAdapter: Bluetooth service is null` line as each app starts, as on
any Android without Bluetooth.

### NFC off too

Build 8 showed the next loop: `com.android.nfc` killed every 15 seconds (`bg anr`, "failed to
complete startup") and started again. Waydroid copies the host's NFC feature files into
`/vendor/etc/host-permissions/` (as it does the IR emitter's), so Android had
`android.hardware.nfc`, `nfc.any`, `nfc.hce`, `nfc.hcef` and `nfc.ese`, but no NFC HAL: the NFC app
waited for `android.hardware.nfc.INfc/default`, which the host serves (NXP's
`android.hardware.nfc-service.nxp`) but `hostaidls.conf` does not pass through. It should stay that
way: Ubuntu Touch uses that HAL itself (`nfcd`, stage 4 item 8), and an NFC HAL serves one client.

The same patch, second switch `WAYDROID_NO_NFC=true` (`build.sh` sets it): `unavailable_nfc.xml`
for every NFC feature (`nfc`, `nfc.any`, `nfc.hce`, `nfc.hcef`, `nfc.uicc`, `nfc.ese`,
`nfc.charging`). The removal comes after all folders are read, the host's included. Without
`nfc.any` the NFC app returns before it starts its service (`NfcApplication.onCreate`).

Build 9 (16 minutes, log `waydroid-23.2-build9.log`):

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` | 1,239,527,424 bytes | `ac448260923f87f46c63ed90c1b21aa54c78f48a68547f4c4d7e322d2cf5e5fc` |
| `vendor.img` | 105,848,832 bytes | `dd07cbba5cb096209c58430ec4d87ba6936d11129c6effc6f00d75317a5251c2` |

On the phone, a new session (Android booted in about 20 seconds) and `show-full-ui`, checked 75
seconds later: the only host feature left is `android.hardware.consumerir`; the NFC app started once
for the boot broadcast and stayed idle (no NFC service, no ANR); `No Bluetooth Service` as before;
the crash log empty, no process restarted; the vibrator, the IR service and the Adreno 750 renderer
as before. Waydroid's NFC app never reached the host's HAL, so `nfcd` was not affected either way.
The maintainer confirmed on the phone: the window and haptics work with build 9.

## W2: sound and network (2026-12-10)

How it is wired (Waydroid's own design, unchanged): sound goes through PulseAudio, network through
a bridge.

- **Sound.** The session bind-mounts the user's PulseAudio socket (`/run/user/32011/pulse/native`)
  into the container. Waydroid's audio HAL (`android.hardware.audio.service`, running as the
  session user) plays and records through it, as one PulseAudio client named `Waydroid`; in
  PulseAudio it is a stream like any app's, on `sink.primary_output`, so the vendor HAL inside
  PulseAudio (stage 4) does the rest. AudioFlinger's output: 48 kHz, 16 bit.
- **Network.** Android has a veth `eth0` (192.168.240.x) on the host's bridge `waydroid0`
  (192.168.240.1, with Waydroid's dnsmasq), and the host masquerades it:
  `POSTROUTING -s 192.168.240.0/24 ! -d 192.168.240.0/24 -j MASQUERADE`, with no outgoing
  interface, so whichever network the host routes through serves Android too. Android sees an
  Ethernet network and validates it itself.

Tests, with build 9 in a session:

- **Network on Wi-Fi.** Android's Ethernet network `IS_VALIDATED`; `ping 1.1.1.1` and a name lookup
  answered from inside.
- **Playback.** A video page on Wikimedia Commons (public domain) opened in Android's browser,
  Jelly, with `am start`. The maintainer: sound from the speaker, a smooth picture. On the host,
  PulseAudio showed the `Waydroid` stream at 48 kHz on `sink.primary_output` (the sink `RUNNING`) and
  the speaker amplifiers (`sia91xx`) starting at 48 kHz; on Android's side one browser track
  delivered 3,635,208 frames (about 75 seconds). PulseAudio saw a new `Waydroid` stream number
  in each 5 second sample: Waydroid's audio HAL reconnects below AudioFlinger's one track. Not heard
  as gaps; left as is.
- **Recording.** Android's Recorder app (the microphone allowed when asked); Android's HAL opened
  the input at 16 kHz, 2 channels. The maintainer: the recording plays back.
- **Mobile data.** Wi-Fi off from 14:27:30 to 14:29:26 (NetworkManager's log). The maintainer:
  Android stayed online. Nothing changes on Android's side; the host routes through `rmnet_data2`.
- **Ubuntu Touch's own sound and MMS, with Waydroid running.** The maintainer: a notification
  sound, a call (audio both ways) and an MMS all worked.
- **The volume keys** changed both volumes, Lomiri's and Android's: Lomiri handles the keys and also
  passes them to the focused Android window. Two volumes in a row: low settings on both multiply.

### One volume, and sound without pops

Four builds, each tested on the phone with the maintainer's OK (images replaced as before, a new
session, the same video page):

- **Build 10: Android's volume fixed.** `device_waydroid_waydroid/0003`, switch
  `WAYDROID_FIXED_VOLUME=true`: an overlay sets `config_useFixedVolume`, so Android plays every
  stream at full level and ignores volume changes (`mUseFixedVolume=true`, music at 15 of 15). The
  maintainer found two problems: Settings' Sound & vibration page crashed, and Ubuntu Touch's volume
  no longer changed the sound at all.
- **Why Ubuntu Touch's volume did nothing.** Its sound indicator never changes the sink's volume
  (`sink.primary_output` stays at 100 %); it changes the volume of a stream role (`multimedia`,
  `alert`, `alarm`, `phone`, through PulseAudio's stream-restore), picked from what is playing.
  Waydroid's stream had no `media.role`, so for the indicator nothing played and the slider moved
  the ringer's volume (`alert`). Before build 10, Android's own volume was what changed the sound.
- **Why Settings crashed.** Not the fixed volume but build 8: without Bluetooth, SettingsLib's
  `LocalMediaManager` stopped before it created its `InfoMediaManager`, and `registerCallback`
  used it (a `NullPointerException` from `MediaOutputPreferenceController.onStart`). An AOSP bug on
  any Android without Bluetooth.
- **Build 11.** `hardware_waydroid/0001`: Waydroid's audio HAL sets `PULSE_PROP` to
  `media.role=<value>` when `ro.vendor.waydroid.pulse_media_role` is set, and libpulse gives every
  stream that role; `0003` sets the property under `WAYDROID_PULSE_MEDIA_ROLE` (`build.sh`:
  `multimedia`). And `frameworks_base/0001`: `LocalMediaManager` creates its `InfoMediaManager`
  without Bluetooth too (routes other than Bluetooth need none), and its Bluetooth lookups check for
  a missing manager. On the phone: Waydroid's streams under `sink-input-by-media-role:multimedia`,
  their volume following the slider and keys (28 % to 96 % in the samples); the maintainer: the
  volume follows. The Sound page still crashed one step later, and the sound had brief pauses, and
  holding a volume key changed the volume, jumped back, and changed it again.
- **The pauses and the jump: underruns.** PulseAudio showed a new `Waydroid` stream every few
  seconds since build 9 (up to about 50 in 5 seconds). The HAL calls `snd_pcm_prepare` when a
  write fails with `-EPIPE`; ALSA's PulseAudio plugin reports every underrun that way (its default
  with a current libpulse), and its prepare drops the PulseAudio stream and creates a new one. A
  pause each time, and while no `multimedia` stream existed the indicator went back to the
  ringer's volume.
- **Build 12.** `device_waydroid_waydroid/0004`, switch `WAYDROID_PULSE_IGNORE_UNDERRUN=true`: an
  `/etc/asound.conf` (which `alsa.conf` loads) with `handle_underrun false` on `pcm.pulse`. And
  `packages_apps_Settings/0001`: `MediaOutputPreferenceController` does nothing in `onStart` and
  `onStop` when it is unavailable (without the Bluetooth feature it is never shown, but its media
  device updates ran Bluetooth-only code). On the phone: one stream for minutes (two in 4 minutes,
  the second after a pause in the video); the Sound page opens. The maintainer: the page and the
  volume key fixed; the sound had pops now, at any volume.
- **The pops: a buffer of 21 ms.** The HAL configures 4 periods of 1024 frames and reports 85 ms of
  latency to Android, but set the ALSA buffer to `out_get_buffer_size`, one period: 21 ms at 48 kHz.
  PulseAudio's buffer for the stream ran empty whenever a write came a little late; since build 12
  each underrun was a short silence instead of a new stream.
- **Build 13.** `hardware_waydroid/0002`: the buffer is `period_size * period_count`, what the
  latency already claimed. A bug fix for any host, no switch. On the phone: the stream's buffer
  latency in PulseAudio 57 to 85 ms (at most 21 ms before), the sink's 21 ms, one stream. The
  maintainer: the pops are gone.

Build 13 (log `waydroid-23.2-build13.log`; the system image as build 12's):

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` | 1,239,543,808 bytes | `54ee55b30199c2e949861f2b19ddc7552544329194aaa73be4b2b8b629ca8d2b` |
| `vendor.img` | 105,848,832 bytes | `686fd8e5b2caffd09600c09767b6df893cff6d9fcc638e368b5363553ae7bccf` |

What one volume means here: Android's sounds are all one PulseAudio stream with the `multimedia`
role, so Android's notifications and alarms follow Ubuntu Touch's media volume, and Ubuntu Touch's
silent mode does not silence them. Android's volume sliders do nothing.

W2 is done: sound out and in, Ubuntu Touch's volume, Wi-Fi and mobile data, and Ubuntu Touch's own
sound, calls and MMS unaffected while Waydroid runs.

## W6: power, sensors, location, codecs (2026-12-10)

### Deep sleep with Waydroid

What Android in the container can do to the host's sleep (read on the phone, build 13):

- **No kernel wake locks.** Waydroid mounts `/sys` read-only (`lxc.mount.auto = ... sys:ro`), so
  Android's suspend service (`android.system.suspend-service`, running) cannot write
  `/sys/power/wake_lock`.
- **No waking alarms.** The container keeps `wake_alarm` and `block_suspend`, but none of Android's
  timers uses an alarm clock: `system_server`'s alarm timers are on `CLOCK_REALTIME`, `MONOTONIC`
  and `BOOTTIME` (clock ids 0, 1, 7), which cannot wake the phone (a scan of every process's
  `fdinfo` for clock ids 8 and 9 found only the host's health HAL, `repowerd` and the host Android's
  `vendor.dpmd`). Android's alarms therefore fire when the phone wakes for something else: an
  alarm clock app in Waydroid would not ring from deep sleep.
- **Not frozen with the screen off.** Waydroid freezes its container (`suspend_action = freeze`)
  when its window is hidden, not when the screen goes off: the container stayed `RUNNING` through
  both runs below, and Waydroid's log has no freeze since that morning.

How it was measured: a snapshot over adb before and after each run (`/tmp/w6-snap.sh` on the phone:
`CLOCK_BOOTTIME` minus `CLOCK_MONOTONIC`, `suspend_stats`, the container's state, and every wakeup
source's counters from `/sys/kernel/debug/wakeup_sources`); between them the phone unplugged, the
screen off, untouched for 8 minutes (each window also includes the minutes plugged in, screen off,
around it). The kernel log was no use: Wi-Fi's wake messages fill its buffer in about 5 minutes.

| Run (2026-12-10) | Window | Asleep | Suspends | Failed |
| --- | --- | --- | --- | --- |
| Waydroid running, its window in front, Steam (UTDeck) also running | 17.2 min | 642 s (62 %) | 162 | 14 |
| Waydroid running, its window in front | 19.4 min | 726 s (62 %) | 160 | 15 |
| Waydroid stopped | 15.8 min | 517 s (54 %) | 118 | 3 |
| Stage 4 baseline (image `dc15fe30...`, no Waydroid) | 8 min | 291 s (61 %) | 121 / 15 as stage 4's table gives them | |

With Waydroid running, a `[timerfd]` wakeup source counted about one wakeup per suspend (160 for
160); with Waydroid stopped, the battery gauge did (118 for 118). Whichever source fires first after
a resume gets counted: the timers are Waydroid's `system_server` and `audioserver`, on clocks that
cannot wake the phone, so they fire right after each resume, they do not cause it. The phone wakes
about every 7 to 8 seconds either way (the modem, Wi-Fi pattern matches, the gauge).

Result: Waydroid running does not keep the phone out of deep sleep; the share asleep is the same
within the noise of these windows. It adds a few failed attempts (15 against 3, freeze and suspend
failures, retried within seconds). Waydroid can stay installed and running on a daily phone as far
as sleep goes; a battery measure over a night is still to do.

### Sensors

Already working, from UBports' `waydroid-sensors` on the host (SensorFW): accelerometer, gyroscope,
light, magnetic field (and uncalibrated), device orientation, pressure and proximity, 8 sensors in
Android's `sensorservice`, with AOSP's fused ones on top. The daemon reports humidity, temperature
and step counter missing; the phone has no humidity or temperature sensor for apps.

### Location: none yet

Android has only its passive and fused providers, with nothing behind them: no GNSS HAL in the image.
The host's GNSS HAL is Ubuntu Touch's (its location service uses it), and a HAL serves one client,
as with NFC. A Waydroid GNSS HAL fed by Ubuntu Touch's location service would be needed.

### Hardware video codecs: not reachable on Android 16

Android lists the `ffmpeg`, `software` and APEX Codec2 stores: software decoding only (the video
in W2 played this way). The host's Qualcomm codecs are a HIDL service,
`android.hardware.media.c2@1.2::IComponentStore/default` (`vendor.qti.media.c2@1.0-service`), not
AIDL, so `hostaidls.conf`'s `IComponentStore/default*` line cannot match. Waydroid has a HIDL path
for host services (`/dev/host_hwbinder`, which the container has, and `hosthals.xml`, which lists
`android.hardware.media.c2` and `gnss`), but the `libhidl` patches that look services up there exist
only for Android 10 and 11 (`base-patches-29`, `-30`), not for 16: `lshal` in the container shows
only its own stores.

### Hardware video codecs: Qualcomm's store in the container (2026-12-10)

The maintainer: video streaming clients are among the main reasons for Waydroid on Ubuntu Touch,
so hardware codecs cannot wait. Porting the `libhidl` and `libhwbinder` host patches (9 each, in
the binder core) to Android 16 would risk everything that works. Instead the host's own codec
service runs inside the container, as the GPU driver already does:

- Waydroid already passes in what it needs: `/dev/video32` (decoder) and `/dev/video33`
  (encoder), every Qualcomm DMA heap, and the host's `/vendor` as `/vendor_extra`; Waydroid's
  `linkerconfig` patch treats `/vendor_extra/bin/` as vendor binaries, with `/vendor_extra/lib64`
  on their paths.
- A live test (the maintainer's OK; the service started by hand as root, nothing written): the
  binary loaded, stopped at its seccomp policy (a fixed `/vendor/etc/seccomp_policy` path); with
  the policies put there in memory (a tmpfs over the folder) it opened the video driver,
  enumerated its components, and was refused only because the image did not declare it.

`device_waydroid_waydroid/0005`, switch `WAYDROID_HOST_QTI_C2=true` (`build.sh`, with
`WAYDROID_HOST_QTI_C2_CODECS=media_codecs_pineapple.xml`, this chip's list):

- `init.host_qti_c2.rc`: `vendor.host-qti-media-c2`, the host's
  `/vendor_extra/bin/hw/vendor.qti.media.c2@1.0-service` as `mediacodec` (the groups of the
  host's own service file; `/dev/video32` and `33` are group `camera` in the container).
- `manifest_host_qti_c2.xml`: `android.hardware.media.c2@1.2::IComponentStore/default`.
- The seccomp policies: the service reads them with `O_NOFOLLOW` (`ReadFileToString`), so a link
  failed (build 14: a crash loop). The image has empty placeholders, and init bind-mounts the
  host's files over them at `post-fs`.
- The codec list: `media_codecs_c2.xml`, which Waydroid's `media_codecs.xml` already includes,
  is a link to the host's `media_codecs_pineapple.xml`, with the `media_codecs_c2_audio.xml` it
  includes. ffmpeg's video codecs rank `0x200` (`debug.ffmpeg-codec2.rank.video`), after
  Qualcomm's, as fallbacks for formats Qualcomm lacks.

On the phone (builds 14 and 15, each with the maintainer's OK):

- `lshal`: `IComponentStore/default` 1.0, 1.1 and 1.2 registered; the service `running`; the
  policies mounted from the host's vendor partition; the crash log empty (build 15).
- Android's codec list: `c2.qti.vp9.decoder`, `c2.qti.av1.decoder`, `c2.qti.avc.decoder` (and
  their low latency and secure versions) before ffmpeg's for each type; HEVC and Dolby Vision
  decoders, AVC, HEVC and HEIC encoders.
- The test video in the browser: Chromium created `c2.qti.vp9.decoder`
  (`cr_MediaCodecBridge: create MediaCodec video decoder ... decoder name c2.qti.vp9.decoder`),
  changing resolution as the player adapted. The maintainer: it plays smoothly.
- The secure decoders and encoders report no capabilities (no `/dev/mem_buf_vm` in the container):
  DRM video (Widevine) is out anyway, as the image has no Widevine.

### Location: a GNSS HAL fed by Ubuntu Touch (2026-12-10)

The maintainer: Ubuntu Touch has no usable navigation app, so location cannot wait either.
Passing the host's GNSS HAL through is no answer: Ubuntu Touch's `lomiri-location-serviced` uses
it (`gps::Provider`), a HAL serves one client, and on older Halium versions, where Waydroid shared
it, Android stopped or took over Ubuntu Touch's GPS (UBports forum reports, and one user's
watchdog patch to the location service). Instead Android gets a GNSS HAL served from the host,
as UBports' `waydroid-sensord` serves the sensors HAL into the container's own binder:

- `overlay/system/usr/libexec/giuliac/waydroid-gnss-bridge.py` (python3-gbinder, dbus-python,
  all already on the phone) registers an AIDL `android.hardware.gnss.IGnss/default`, version 2,
  in Waydroid's own service manager (`/dev/anbox-binder`, protocols as Waydroid's tools,
  `aidl6` and `aidl3`). While Android asks for fixes (`start`, `stop`) it holds a session with
  `lomiri-location-serviced` on the system bus, as any Ubuntu Touch app (the D-Bus protocol read
  from lomiri-location-service's `codec.h`), and forwards each `UpdatePosition` (with the last
  speed and heading) as a `GnssLocation`. The `getExtension*` calls are refused as unsupported.
- `device_waydroid_waydroid/0006`, switch `WAYDROID_HOST_GNSS_BRIDGE=true`: the image declares
  that HAL. `system_server` waits for a declared IGnss at boot (`waitForVintfService`): seen once,
  with the bridge dead, Android had not finished booting after 3 minutes. So the bridge runs for
  the whole user session, idle until Waydroid starts:
  `usr/lib/systemd/user/giuliac-waydroid-gnss.service`, wanted by `default.target`.

What the live tests found (build 16, with the maintainer's OK; the bridge run from `/tmp`):

- python3-gbinder 1.3.1 crashes writing a null object, takes only unsigned numbers in
  `append_int32`, and its death notifications fail (no `notify_func_callback`), like its
  registration handler: the bridge refuses the nullable extensions too, writes the exception code
  as unsigned, keeps one service manager and one local object for its life, and knows Android's
  end is gone when a callback fails or the service manager disappears. It then survived two
  session cycles, registering again each time.
- As root, the location service refused it ("Client lacks permissions"): it asks the trust agent
  of the caller's own session, and root has none. In the user's session it is granted without a
  prompt (an unconfined program).
- Indoors the GPS saw satellites but had no fix before the browser gave up (24 s). Outdoors, the
  maintainer: OpenStreetMap in Android's browser shows the position. The bridge's log: the first
  fix 1 s after Android asked, then one a second, accuracy 8 m, then 4 m.

Ubuntu Touch's location toggle and its trust rules apply to Android too: with location off,
Android gets nothing.

Build 16 (log `waydroid-23.2-build16.log`):

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` | 1,239,543,808 bytes | `c2cad8835900c147a0675f5ab20f85cc5063778cb854b00a63f0b7f1b88ecb2d` |
| `vendor.img` | 105,861,120 bytes | `14eb78a319772ac84e60574b5ac5a885e5ce7aac2675e57a37c92c3f28461c93` |

The bridge and its user unit are in the root filesystem's overlay. The maintainer chose to rebuild
the Ubuntu Touch image rather than install them by hand: `sh tools/build-rootfs.sh devel`
(5.5 minutes, `ubuntu.img` `8ed8d2d2...`; the script, the unit and the `default.target.wants` link
checked inside it with `debugfs`), sent with `tools/update-rootfs.sh` with the maintainer's OK,
installed and rebooted by the maintainer.

After that reboot Waydroid, started from its icon, stayed on LineageOS's boot animation. The
bridge had started with the session and found `/dev/anbox-binder` but could not open it
("Permission denied": Waydroid makes its binder devices usable by everyone only when its
container starts), and an exception in its timer callback ended the timer, so it never registered
and `system_server` kept waiting. Restarting the user unit registered it, and Android finished
booting 15 seconds later. The fix: the bridge opens the device only once it may (`os.access`), and
an error in a round is logged without ending the timer.

The image again (`ubuntu.img` `5ac543f4...`, the script inside identical to the repository's),
sent with the maintainer's OK, installed and rebooted by the maintainer, who then opened Waydroid
from its icon: past the boot animation to the launcher. The bridge's log: started with the session
(17:53:57), waiting without errors; registered at 17:54:21, within its 2 second round of the
container's start; Android's callback 5 seconds later. The Codec2 store registered as well, the
crash log empty.

| Ubuntu Touch image (devel) | SHA-256 |
| --- | --- |
| `ubuntu.img` | `5ac543f445707899d76aba986aaa88f3936e78ad878eeaa3bd45d6704537a86b` |
| `userdata-ut.img` | `3b0f50ab463b72709dc6c038f64522e17f0571e6b0472086e106b2755f41b5d4` |

### Found on the way: the host's camera provider aborts when Waydroid stops

At each `waydroid session stop`, Qualcomm's camera provider on the host
(`vendor.qti.camera.provider-service_64`) logs `binderDied: Binder Died; unlinkToDeath and abort the
provider!!!` and aborts (`SIGABRT`, a tombstone); init starts it again. Its client was Waydroid's
camera service. Six provider processes since that morning's boot, one per session stop. If Ubuntu
Touch's camera app used the camera at that moment, it would lose it. For W5.

## W4: display (2026-12-10)

With build 16 and the Ubuntu Touch image `5ac543f4...`, read on the phone and tried by the
maintainer:

- **120 Hz.** Android sees one mode, 1264 x 2652 at 120 Hz (SurfaceFlinger's `activeMode`,
  `peak-refresh-rate` 120). Its vsync is a timer in Waydroid's hwcomposer, set from the refresh
  rate Mir gives for its output (`refresh=120000`, in mHz). While the maintainer scrolled Android's
  Settings for about 25 seconds, the panel took 113 to 119 new frames a second
  (`tools/phone-debug/fps-panel.py`: `measured_fps` of the display driver; the panel's own period
  8.32 ms, 120.2 Hz), and Android's `gfxinfo` for Settings counted 3,351 frames, 5 janky
  (0.15 %), no missed vsync, the 99th percentile 9 ms. The maintainer: it feels smooth. (Android
  16 no longer answers SurfaceFlinger's old frame counter, transaction 1013.)
- **Rotation** follows the phone (the maintainer).
- **Geometry.** The panel is 1264 x 2780; Lomiri's indicator bar takes its top 128 px, and
  Waydroid's window is the rest, 1264 x 2652, which is Android's display, unscaled (the
  hwcomposer's state dump: `geometry: scale=1.0000 width=1264 height=2652 full=1264x2780`). Android
  draws its own status bar (88 px) and navigation bar (151 px) inside it.
- **The camera cutout** (stage 3's vendor values: an ellipse 70 x 64 px centred at x 632, y 79)
  lies inside Lomiri's bar, between two of its icons: it never covers Android (the maintainer).
  Android is told of no cutout (`DisplayCutout` empty), which is right for a window below the bar.

The maintainer asked whether Lomiri's bar should show all the time with Waydroid. It does
because Waydroid's window never asks for fullscreen: this hwcomposer sets maximized, minimized,
title and app id on its `xdg_toplevel`, never fullscreen, and Lomiri hides its bar only for
fullscreen windows. The result is two status bars one under the other, Lomiri's 128 px and
Android's 88 px.

Fullscreen was considered and set aside: with a fullscreen window Lomiri hides its bar but keeps a
drag handle across the top edge, as tall as its minimized bar (`minimizedPanelHeight`, 3 grid
units, `Panel/WithCutouts/LomiriPanel/PanelMenu.qml`; `fullscreenMode` in `Shell.qml`), which takes
every downward swipe starting there. Android's notification shade would then be reachable only
from the strip of its status bar below that handle (about 56 px with the cutout's height), next to
Lomiri's. Two bars keep the two gestures apart: Lomiri's from the top edge, Android's from its
status bar. The maintainer's decision: keep both bars. W4 is done.

## W5: camera (2026-12-10)

Two camera services share Qualcomm's provider (`vendor.qti.camera.provider-service_64`, AIDL
`ICameraProvider/vendor_qti/0`): Halium's `camera_service`, which Ubuntu Touch's camera app uses
(Camera API 1 through `libcamera_compat_layer`, stage 4 item 7), and Waydroid's `cameraserver`
through `/dev/host_binder`. Both list the same six cameras.

Tests with the maintainer (build 16, then build 17), each with their observations:

- **Waydroid's camera** (LineageOS's Aperture): preview, photos, the front and rear cameras work.
  Video recording stayed at 0:00 and saved nothing.
- **Why video failed.** CameraX (Aperture's camera library) renders video frames through an OpenGL
  stage (`DefaultSurfaceProcessor`, for a 90 degree rotation and a crop), so the encoder gets RGBA
  frames, as screen recording gives it on Android. The buffers came in Qualcomm's compressed
  layout: Qualcomm's encoder logged `RGBA8888_UBWC is not a supported pixel format!` and dropped
  every frame, so no keyframe came and the recorder never started its file. Its store also ran
  without its target's spec (`Couldn't read target-id, target-id = default is chosen`): it reads
  `vendor.media.target_variant` (the host: `_pineapple`; Waydroid: unset) and then
  `/vendor/etc/media<variant>/video_system_specs.json`, whose encoder settings include whether it
  asks producers for a linear or a compressed layout (`enc_linear_color_format`).
- **Build 17**, `device_waydroid_waydroid/0005` extended (switch
  `WAYDROID_HOST_QTI_C2_TARGET_VARIANT=_pineapple`): the property set, and
  `/vendor/etc/media_pineapple` linked to the host's folder. On the phone: no target-id warning;
  a 5 second video recorded with Qualcomm's hardware encoder (`c2.qti.avc.encoder`, through the
  same OpenGL stage), the muxer started with a video and an audio track, no rejected frame. The
  maintainer: the video plays (with the hardware decoder); a 60 fps video looks like 60 fps.
- **Ubuntu Touch's camera after Waydroid's.** The first time, after Aperture, Ubuntu Touch's camera
  app showed "Cannot access camera" (its message for missing permission "or another error"); the
  provider's per-frame logging had pushed that moment out of the log. Repeated with logs running,
  Aperture released the camera when it left the screen (`Stop camera streaming`, the torch status
  back to available a second later), and Ubuntu Touch's camera opened and streamed; with build 17
  the maintainer: it works, the viewfinder stayed open. The first failure was not seen again.
- **Both at once.** Ubuntu Touch's camera first, then Aperture: Aperture gets the camera and Ubuntu
  Touch's camera loses it (its error dialog). One camera user at a time, the newer one winning,
  as on Android between apps.
- **Waydroid stopping.** Closing Waydroid's window leaves the session running. Stopping the
  session (`waydroid session stop`) makes the provider abort (W6) and init start it again (a new
  process in the same second); Halium's camera service attached to the new one by itself 3 seconds
  later (`ready with 6 camera devices`), and the maintainer: Ubuntu Touch's camera works right
  away and takes photos. A camera in use by Ubuntu Touch at that moment would be cut off.

Build 17 (log `waydroid-23.2-build17.log`):

| File | Size | SHA-256 |
| --- | --- | --- |
| `system.img` | 1,239,543,808 bytes | `375f573424f9b3c71773a2a10854fe33effe11c2ab3b077edffe20471e7ea6c7` |
| `vendor.img` | 105,861,120 bytes | `4ff79be1f833d188c275be023a247e1c70a571df14e7cabfdf7cc68d20b75410` |

W5 is done: no switching service is needed (unlike felix's), as long as one side uses the camera at
a time.

## W7: an install without a wrapper (2026-12-10)

The plan was a pre-installed image folder in the root filesystem. Waydroid has a better way in:
`waydroid init -c SYSTEM_CHANNEL -v VENDOR_CHANNEL` downloads images from OTA channels itself, the
way Waydroid's own servers and installer apps work, with no image folder and no root filesystem
change (`ubuntu.img` would otherwise grow by about 1.3 GB). Read in the installed tools
(`helpers/images.py`, `actions/initializer.py`):

- Waydroid fetches `<system channel>/lineage/waydroid_<arch>/VANILLA.json` and
  `<vendor channel>/waydroid_<arch>/HALIUM_16.json`, each
  `{"response": [{"datetime", "filename", "id", "romtype", "size", "url", "version"}]}`; it
  downloads the zip at `url`, checks its SHA-256 against `id`, and unpacks it into
  `/var/lib/waydroid/images`. `waydroid upgrade` takes a newer `datetime` as an update.
- `<arch>` is `arm64_only` on this phone: Waydroid detects that the CPU cannot run 32-bit code
  (`helpers/arch.py`), as the images are built (`waydroid_arm64_only`).
- A forced `init` (`-f`) on an initialized phone rewrites `waydroid.cfg` and the images, stops and
  starts a running container, and leaves Android's data (`~/.local/share/waydroid`) alone.

`tools/waydroid/make-ota.sh BASE_URL [ZIP_URL_BASE]` turns `out/waydroid-images/` into the two zips
(`lineage-23.2-<date>-giuliac-system.zip` and `-vendor.zip`, the image at the zip's root) and the
two JSON files, in `out/waydroid-ota/`; the date is the images' build time, so a rebuild is an
update. For build 17: the system zip 979,331,494 bytes (`08d364a9...`), the vendor zip 44,521,222
bytes (`b1049571...`), under GitHub's 2 GB limit for a release file.

The test (the maintainer's OK): the computer served `out/waydroid-ota/` over the USB network
(`python3 -m http.server`, bound to its USB address only), and the phone ran the user's command,
`sudo waydroid init -f -c http://10.15.19.13:8765/system -v http://10.15.19.13:8765/vendor`. In
60 s it detected `arm64_only`, stopped the running container, downloaded and validated both zips,
unpacked them, and started the container again; `waydroid.cfg` then names both channels, the
images are byte for byte build 17, Android booted in about 10 seconds, and the GNSS bridge
registered. `sudo waydroid upgrade` then read both channels, downloaded nothing, and restarted
the container (it restarts it even with nothing new, and with it the host's camera provider).

Publishing, the maintainer's step, with the release that first ships the GNSS bridge (its images
need the bridge to boot):

1. `sh tools/waydroid/make-ota.sh https://raw.githubusercontent.com/alpha-liu-01/giuliac-ut/main/waydroid/ota https://github.com/alpha-liu-01/giuliac-ut/releases/download/<tag>`
2. The two zips from `out/waydroid-ota/zips/` attached to that release.
3. The two JSON files copied to `waydroid/ota/system/lineage/waydroid_arm64_only/VANILLA.json` and
   `waydroid/ota/vendor/waydroid_arm64_only/HALIUM_16.json` in the repository and pushed.

`INSTALL.md` has the user's section ("Android apps (Waydroid)", for v0.1.0-alpha.4): the command,
the release it needs, and what differs from Android on its own phone.

The test phone's `waydroid.cfg` still names the test server; `waydroid upgrade` fails there until
it is set up again with the published channels.

### Waydroid Helper, and stopping Waydroid

The maintainer installed Waydroid Helper (OpenStore, `waydroidhelper.aaronhafer` 3.4.0, an
unconfined click) and asked whether it helps here. Read on the phone:

- Its installer runs `sudo waydroid init` with Waydroid's official channels, or, when the official
  vendor channel has no `HALIUM_14` entry, Volla's Android 16 images. Neither starts on this phone
  (no 32-bit ARM, none of the port's changes); on an initialized Waydroid it changes nothing
  ("Already initialized"). Its uninstaller stops `waydroid-container` and deletes
  `/var/lib/waydroid/*`, which is right for this port too.
- Its useful parts: a "Waydroid Stop" entry in the app list (`waydroid session stop`), and showing
  or hiding Android apps' entries.
- Its check for Android 16 support reads `/usr/lib/waydroid/tools/helpers/lxc.py` for `vintf`
  (UBports' package has it).

Nothing in Ubuntu Touch's interface stops Waydroid: closing its window from the app switcher leaves
the session running (seen in W5). `waydroid session stop` stops it; Waydroid Helper's entry is that
command. The new `INSTALL.md` section says so.

### Files between Ubuntu Touch, Android and a computer (2026-12-10)

The maintainer asked how Android's files are reached from Ubuntu Touch or a computer.

Android's shared storage (DCIM, Download, Pictures and the rest) is a plain folder on the host,
`~/.local/share/waydroid/data/media/0`, the only host folder Waydroid 1.6.3 mounts into the
container (`helpers/lxc.py`, `generate_session_lxc_config`). Android's users own it (the media
provider's uid 10096 and the group `media_rw`, 1023, modes 2770), so `phablet` stops at
`data/media` with "Permission denied"; root reads it. A file copied in as root would need
Android's owners set by hand, and Android's media index would not know it. Nothing shows Android's
photos in Ubuntu Touch's Gallery or over MTP. MTP is Ubuntu Touch's: the USB gadget is the host's,
and the container has no USB function.

`adb` does both directions properly. Waydroid sets `ro.adb.secure=1`, so Android asks to accept
each key; `waydroid adb connect` runs the host's `adb` (Ubuntu Touch ships `/usr/bin/adb`) against
the container's address from the DHCP leases, 192.168.240.112. Tested with USB debugging turned on
in Android's developer options:

- **On the phone:** `waydroid adb connect`, the key accepted in Android's window, then a 1 MiB
  random file pushed from the phone's `/tmp` to `/sdcard/Download/` and pulled back: the same
  SHA-256 at all three places. The pushed file is owned by the media provider and `media_rw`, and
  the media index lists it (`relative_path=Download/`, owner `com.android.shell`), since `adb push`
  to `/sdcard` goes through Android's storage layer.
- **From the computer, without ssh:** the container's address exists only inside the phone, and
  `adb forward` reaches only the far side's own localhost, so two forwards in a chain:
  on the phone `adb -s 192.168.240.112:5555 forward tcp:5556 tcp:5555` (the phone's localhost to
  Android's adbd), on the computer `adb forward tcp:5557 tcp:5556`, then
  `adb connect localhost:5557`. Android asked once more, for the computer's key. Then: the file
  above pulled to the computer (same SHA-256), a 20 MiB file pushed (same SHA-256, about
  28 MB/s), `logcat` read. The phone's adb server has to keep running for the chain.

Test files, forwards and connections were removed afterwards; the phone keeps its adb key in
`~/.android` (adb's own place, made by the first connect). A shared folder (a bind mount of an
Ubuntu Touch folder into Android's storage, as Waydroid's documentation suggests) was not tried:
Android writes with its own owners, and its media index does not see changes made underneath it.

## W8: sharing, the inventory (2026-12-10)

As stage 7 did for Ubuntu Touch's own components: each change, who else it helps, where it belongs,
and what upstream has. Nothing sent yet.

### How it was checked

- Waydroid's three Android 16 repositories (`waydroid/android_device_waydroid_waydroid`,
  `android_hardware_waydroid`, `android_vendor_waydroid`, branch `dev/lineage-23.2`) cloned again:
  their heads are still the bases this port's tree was synced at (device `3d278f5` of 2026-11-06,
  hardware `2341e57` of 2026-12-04, vendor `d671dd1` of 2026-11-30), so every patch applies as it
  is. Same for `WayDroid-ATV/android_external_minigbm` (`lineage-23.2`, `9b85c0b` of 2026-05-19).
- Who works there: since August, all of the device tree's commits and nearly all of the hardware
  and vendor ones are TheKit's, pushed directly. Outside pull requests go to `lineage-20`
  (Android 13), and are merged there by Waydroid's maintainers.
- Open pull requests and UBports' merge requests read with `gh` and `glab`; python-gbinder's
  source read at its head (`86b8feb`, 1.3.1).

### What the check found

1. **Waydroid's `system/core` 0020 (ashmem) no longer applies** to LineageOS 23.2 since
   "ashmem: Only handle size-sealed memfds" (b/498720726, LineageOS `833a078`, merged
   2026-08-19; not the December update, as W3 said), and `apply-waydroid-patches` stops there (W3, our first build
   run). Nobody can build `dev/lineage-23.2` against current LineageOS without a fix. Our rebase
   (`tools/waydroid/patches/base-patches-36/system/core/0020`) keeps the new seals check. The most
   urgent item, and useful to everyone.
2. **The playback buffer fix is already offered.** `android_hardware_waydroid` PR #91 (Sebby37,
   to `lineage-20`, open, reviewed) makes the same change as `hardware_waydroid/0002`, and also
   scales the period with the sample rate (since #80, Android 13 opens up to 192 kHz). Our part:
   a test report there (the pops on a phone's PulseAudio, gone with the 4-period buffer), and a
   word that `dev/lineage-23.2` needs it too.
3. **Codec2 overlaps, without conflict.** TheKit passes a host's **AIDL** Codec2 stores through
   (`android_vendor_waydroid` `535c33d`, 2026-11-07; UBports' `waydroid` package MR !38, open).
   Qualcomm's store is still **HIDL** on Android 16 hosts, which that cannot reach; our
   `device_waydroid_waydroid/0005` runs the host's Qualcomm service inside the container instead.
   The two cover different hosts.
4. **GPS overlaps, from another source.** Device PR #13 and hardware PR #67 (ayasa520, to
   `lineage-20`, open since 2025-10, no review) add a HIDL 1.0 GNSS HAL reading NMEA from a serial
   port. Ours (0006 and the bridge) serves AIDL `IGnss` from the host's location service. No
   conflict either.
5. **A fixed volume overlaps a default.** Device PR #17 (supechicken, `lineage-20`) sets Android's
   default volume to its maximum; our 0003 fixes it there (with the media role, the host's volume
   is the only one).
6. **python-gbinder's faults are not fixed upstream** (`erfanoabdi/gbinder-python`, 1.3.1, the
   version UBports packages): `append_local_object(None)` dereferences a null pointer (Cython lets
   `None` through a typed argument), `append_int32` takes `unsigned int`, and callbacks get a
   `void*` to a Python object it does not keep alive. That last one is issue #22 (open,
   2026-11), and is likely what our death handlers hit (a callback on an object of the wrong kind).
7. **UBports' `waydroid` package** has 13 patches, and MR !39 (TheKit, open): a
   `waydroid-session.service` user unit that the app entries start, so closing the launcher no
   longer stops Waydroid. Nothing there yet stops a session from the shell (W7).

### The inventory

| Change | In this port | Upstream (branch) | Who else | Size |
| --- | --- | --- | --- | --- |
| ashmem 0020, rebased on the memfd seals check (b/498720726) | `base-patches-36/system/core/0020` | `android_vendor_waydroid` (`dev/lineage-23.2`), replacing its 0020 | everyone building Android 16 images | 15 |
| Host gralloc4 (an AIDL allocator) and host AIDL HALs: IR emitter, vibrator | device 0001, `vendor_extra/0001` | device and vendor (`dev/lineage-23.2`) | hosts with gralloc4 and those HALs (most Android 13 and later phones) | 64, 3 |
| Bluetooth and NFC left to the host, Settings without Bluetooth | device 0002, `frameworks_base/0001`, `packages_apps_Settings/0001` | device; the two as `base-patches-36` patches in vendor | every Ubuntu Touch and Droidian host, where the host owns Bluetooth | 62, 15, 8 |
| A PulseAudio media role, a fixed Android volume | device 0003, `hardware_waydroid/0001` | device, hardware | hosts that set volume by role (Lomiri) | 18, 9 |
| PulseAudio streams kept over underruns | device 0004 | device | any PulseAudio host (the volume reset) | 13 |
| The playback buffer | `hardware_waydroid/0002` | hardware: PR #91 has it (`lineage-20`) | every host | 6 |
| Qualcomm's HIDL Codec2 store in the container | device 0005 | device | Qualcomm hosts (Android 12 to 16) | 58 |
| A GNSS HAL served by the host, and its bridge | device 0006; `waydroid-gnss-bridge.py` and its user unit | device; the bridge: UBports (the `waydroid` package, or beside `waydroid-sensors`) | every Ubuntu Touch host with GPS | 16; the bridge |
| `show-full-ui` gets its window on a still screen | `lineage-sdk/0001` | vendor, as `base-patches-36/lineage-sdk/0026` | every host (a launcher or setup wizard left blank) | 31 |
| The external camera provider on 64-bit-only products | `hardware_interfaces/0001` | vendor, as a `base-patches-36` patch | 64-bit-only builds (upstream added an x86 one, `19347d3`) | 4 |
| The minigbm wrapper only with Mesa | `external_minigbm/0001` | `WayDroid-ATV/android_external_minigbm` (`lineage-23.2`) | builds without Mesa (all Halium hosts) | 4 |
| python-gbinder: null objects, signed numbers, callback lifetimes | worked around in the bridge | `erfanoabdi/gbinder-python` (`main`); UBports packages it | anyone writing gbinder services in Python | not written |
| `showFullUI()` instead of the status bar hack; a Stop entry; the allocator declared on gralloc4 hosts | not changed (W4, W7) | UBports' `waydroid` package | every Ubuntu Touch device | not written |

The device switches are build-time options, off by default, so they change nothing for Waydroid's
own images. Upstream may prefer some of them as runtime choices (for example, 0005 started only
when the host has Qualcomm's service). That is a question for TheKit, not something to decide in
a pull request.

### A first order (proposal)

1. **The ashmem 0020 rebase**, a pull request to `android_vendor_waydroid` `dev/lineage-23.2`:
   small, a build fix, and needed by everyone now.
2. **A test report on hardware PR #91**, which also asks for it on `dev/lineage-23.2`.
3. **One issue on `android_device_waydroid_waydroid`**, to TheKit, listing the rest of the Android
   16 changes (device 0001 to 0006, the `base-patches-36` additions, minigbm), with links to the
   patches in this repository, and asking which he wants, as switches or at run time. A pile of
   unasked pull requests to a branch one person pushes to directly would be harder to review.
4. **python-gbinder**: a pull request for the three faults, built and tested against the bridge on
   the phone first, and a comment on issue #22.
5. **UBports' `waydroid` package**: after 3, as merge requests (the GNSS bridge's home, a Stop
   entry, `showFullUI()`), since TheKit reviews both.

### Drafts 1 to 3 (2026-12-10)

Prepared at the maintainer's request, for them to read before anything is sent:

- **The ashmem 0020 pull request.** A closer look changed the picture. The conflicting LineageOS
  commit is "ashmem: Only handle size-sealed memfds" (`833a078`, merged 2026-08-19), not the
  December update. Waydroid's exported 0020 (exported 2026-11-06) still has the context from
  before it, so it fails on a fresh sync. WayDroid-ATV's `android_system_core` fork, from which
  the patches are exported, has its own resolution (`d322297`), which returns
  `has_memfd_support()` at once on EPERM and so also skips the new seals check. Ours keeps that
  check. Checked: upstream's 0011, 0019 and our 0020 apply in order to LineageOS's current
  `ashmem-dev.cpp` (`eb2de73`), with the same result as the file our builds compiled; upstream's
  0020 does not apply. One commit on a local branch of `android_vendor_waydroid`, with the patch
  message made neutral (no Change-Id); this repository's copy now has the same message (the code
  is unchanged).
- **A comment on hardware PR #91**: the pops and their fix on this phone, and the request for
  `dev/lineage-23.2`.
- **An issue to TheKit** (GitHub `NotKit`) on the device repository, listing the other changes
  with links to the patches here, and asking which he wants, as switches or at run time.

Sent the same day, at the maintainer's OK, from the maintainer's GitHub account:

| What | Where |
| --- | --- |
| Draft pull request "base-patches-36: rebase 0020 on the memfd seals check" (one commit, `4c7e58b`, from the fork `alpha-liu-01/android_vendor_waydroid`, branch `ashmem-0020-seals-check`) | [android_vendor_waydroid#66](https://github.com/waydroid/android_vendor_waydroid/pull/66), base `dev/lineage-23.2` |
| The test report | [a comment on android_hardware_waydroid#91](https://github.com/waydroid/android_hardware_waydroid/pull/91#issuecomment-7608681269) |
| "Android 16 (dev/lineage-23.2): changes from an Ubuntu Touch phone port. Which would you want?" | [android_device_waydroid_waydroid#19](https://github.com/waydroid/android_device_waydroid_waydroid/issues/19) |

Next, as the order above: python-gbinder (4) and UBports' `waydroid` package (5), the latter
after TheKit's answer to #19. #66 stays a draft until the maintainer marks it ready.

### python-gbinder: five fixes, tested on the phone (2026-12-10)

Our earlier error messages, found again in the W6 test logs, gave the causes:
`'gbinder.Client' object has no attribute 'notify_func_callback'` (a death notification reaching
a freed `RemoteObject` whose memory a `Client` had taken) and
`'gbinder.ServiceManager' object has no attribute 'registration_func'` (an undeclared attribute).
Reading the source found two more of the same kind.

Five commits on gbinder-python's `main` (`86b8feb`), kept in `tools/gbinder-python/0001` to
`0005` (the port's images do not use them; the bridges keep their workarounds until a fixed
package exists):

1. `append_int32` and `append_int64` take signed values too, and pass the bits on.
2. `None` writes a null object (libgbinder writes a NULL object without an offset, so the kernel
   passes it as null). `Reader.read_object()` returns `None` for a null object, as the reply and
   request versions already did. Until then, our `qcrilam-bridge.py`'s `obj is None` check could
   never be true: the null-object half of this fault showed up only in the test.
3. `ServiceManager` declares `registration_func` and `add_service_func`.
4. Death, presence and registration handlers hold a reference to their Python object until
   removed; `remove_handlers()` no longer leaks its id array.
5. A `LocalObject` that owns its callback clears it on deallocation
   (`gbinder_local_object_drop()`); `drop()` no longer leaves its pointer for a second unref.
   This covers issue #22 only partly: a transaction already on its way on another thread at
   that moment is not covered.

Built for arm64 in `tools/biometryd`'s Docker image (UBports' libgbinder 1.1.52, Cython 3.0.8,
Python 3.12), `-Wall` without warnings, each commit on its own. Tested on the phone with the
maintainer's OK: `tools/gbinder-python/gbtest.py` (a test service and a client, two processes,
on Waydroid's binder, `giuliac.gbtest` registered only during the test), from the phone's
`/tmp`, with the fixed build and with `main` built the same way:

| Check | `main` | Fixed |
| --- | --- | --- |
| registration handler | AttributeError | called |
| `append_int32(-7)`, `append_int64(-5)` | OverflowError | -7 and -5 arrive |
| `append_local_object(None)` | segmentation fault | a null object arrives |
| a transaction after the service let go of its `LocalObject` | the service segfaults (5 of 5) | status -74, the service runs on (5 of 5) |
| a death handler on a `RemoteObject` nobody keeps | the client segfaults (5 of 5) | called (5 of 5) |

Afterwards: `/tmp/gbtest` removed, no test process left, `giuliac.gbtest` not registered,
Android booted, the GNSS bridge active and registered.

Two slips on the way, neither ran anything harmful: a build command with `rm -rf` on a variable
path (stopped by Claude Code's safety check before it ran; the builds then used new folders), and
a `pgrep -fa` listing whose pattern matched the calling shell (it only listed). The first link
also put the libraries before the source file, so `--as-needed` dropped libgbinder; fixed by the
order.

Sent on 2026-12-11. `erfanoabdi/gbinder-python` now redirects to `waydroid/gbinder-python`, so
both landed there:

| What | Link |
| --- | --- |
| Draft pull request, the five commits, from the fork `alpha-liu-01/gbinder-python` | https://github.com/waydroid/gbinder-python/pull/24 |
| Comment on issue #22 (the `LocalObject` crash), pointing at #24 and at what it does not fix | https://github.com/waydroid/gbinder-python/issues/22#issuecomment-7624303863 |

## A Waydroid Helper for this port (2026-12-11)

The maintainer asked for an app like Waydroid Helper that works with this port, without its
emojis, so that Waydroid needs no terminal. Waydroid Helper (GPL-3.0, Python and QML, about 1,700
lines) is forked as `alpha-liu-01/WaydroidHelper`, branch `giuliac`, in
`~/Documents/GitHub/WaydroidHelper`; four commits on upstream's `1e85952` (3.4.0). Pushed on
2026-12-11 (https://github.com/alpha-liu-01/WaydroidHelper/tree/giuliac); not published. The app
id is `waydroidhelper.alphaliu01`, so it installs next to the original.

### What the original does here

Read from its source and on the phone:

- **Install:** official or Volla images, which do not start here (W7), and a Google apps option.
  It drives `bash` and `sudo -s` with pexpect and waits for image names in the output, so a failed
  download leaves it waiting for good; on an installed Waydroid it says "Installation complete!"
  although `waydroid init` did nothing ("Already initialized").
- **Show or hide apps:** it sets `NoDisplay` in Waydroid's `waydroid.<package>.desktop`. UBports'
  `waydroid` 1.6.3 sets `NoDisplay=true` on every app entry each time Android starts
  (`services/user_manager.py`, `updateDesktopFile`, "Hide semi-broken per-app launchers by default
  for now"), so a shown app is hidden again at the next start. On the phone all 13 entries were
  hidden; the `INSTALL.md` line "Android's apps appear in the app list too" was wrong and is
  corrected.
- **Stop entry, uninstall:** they work here as they are.
- Nothing to start, stop or update Android, and nothing shows whether it runs.

### The fork

- **Emojis:** the five main menu entries ended in an emoji and `>`; plain titles now, with
  Lomiri's chevron (`ProgressionSlot`), also in the four translations.
- **Ports with images of their own** (`src/port.py`): this phone is known by
  `ro.product.device` (`OP5D2BL1`) or `/usr/libexec/giuliac`. There, the installer uses the port's
  channels and offers no Google apps; it refuses before v0.1.0-alpha.4 (it checks for
  `waydroid-gnss-bridge.py`). Images from Waydroid's or Volla's servers are named as ones that do
  not start; then, or with any other source (the test server), "Switch to this port's images"
  runs `waydroid init -f` with the port's channels. A forced init replaces the images and leaves
  `~/.local/share/waydroid` alone (`actions/initializer.py`), so Android's apps and data stay; read
  in the code, the switch itself is not tested.
- **Main page:** Android's state (from `waydroid status` and `waydroid.cfg`: installed, running or
  stopped, the images' date and source), every 4 seconds while the page is shown; Open
  (`application:///Waydroid.desktop` through the URL dispatcher) and Stop
  (`waydroid session stop`).
- **Updates:** a page for `sudo waydroid upgrade`, with download progress.
- **Android apps:** an app switched on gets an entry of its own,
  `waydroidhelper.<package>.desktop`, copied from Waydroid's (marked `X-WaydroidHelper-Source`),
  refreshed from it, and removed with the app. Waydroid only rewrites and cleans up
  `waydroid.*.desktop`.
- **Root commands:** `sudo -S` on the command itself, in a thread of their own, ending with its
  exit status: wrong passwords, failures (Waydroid's `ERROR:` line) and "already installed" are
  reported, and the status keeps updating meanwhile.
- The stop entry is a switch on the main page; the help page lists commands for using Waydroid
  (status, stop, upgrade, `adb connect`, logs) instead of `waydroid`'s options.

### Tests

On the PC: the app list logic against copies of the phone's entries; the root command runner
against a fake `sudo` printing Waydroid 1.6.3's output (progress, both images, a wrong password,
nothing new, a failure); the status on three channel setups (the test server, the port's
channels, Waydroid's servers); `clickable build`; `qmllint` on every QML file.

On the phone (the maintainer's OK of 2026-12-11; this image has no `pkcon`, so the click was
installed with `sudo click install --user=phablet --allow-unauthenticated`). Screenshots with
`mirscreencast`, one frame through `/run/user/32011/mir_socket`. The buttons were not tapped;
their code was run from the shell on the phone (the installed app's `src/`), and the app was
watched for the result:

| Check | Result |
| --- | --- |
| The app starts | yes, after one fix: `Label.padding` is not in Lomiri.Components 1.3, and the first build quit at once (`qmllint` does not see that) |
| Main page | Stopped, "Images of 2026-12-10, from 10.15.19.13:8765.", Open and Stop, "Switch to this port's images"; no emojis |
| Status | 0.18 s for one check; the page went from Stopped to Running by itself |
| Open (the URL the button opens, sent with `lomiri-url-dispatcher`) | Android started, its home screen shown |
| Stop (`session.stop()`) | stopped in 1.2 s |
| Calendar switched on | `waydroidhelper.org.lineageos.etar` in `lomiri-app-launch-appids`; launched from it with Android stopped, Android started and Calendar opened |
| The next Android start | Waydroid rewrote its own Calendar entry (`NoDisplay=true`), ours stayed (`NoDisplay=false`) |
| Stop entry | listed; launched, Android stopped within 3 s, no unit left behind |
| Switched off again | our entries gone, Waydroid's untouched |
| Check for updates, Android stopped, the test server down | 0.4 s, "ERROR: Failed to get system OTA channel"; `waydroid.cfg` unchanged |

Found on the way: an app entry started with Android stopped becomes Android's session itself
(`waydroid app launch` starts the session in the entry's systemd unit). Lomiri does not treat it as
a running app (Android's window is not attached to it): `lomiri-app-stop`, which closing a card
runs, did nothing, and in the background the process was not paused (30 s, `cgroup.freeze` 0).
UBports' own Waydroid icon starts the session the same way. Stopping Android ends the unit.

Not tested: the pages behind the menu (apps, help, updates, the installer) and the password
prompt on screen, the switch to the port's channels (about 1 GB), and the uninstaller.

Afterwards: Android stopped (as before the test), Calendar hidden, no stop entry, the app
installed and open; `/tmp/whtest` removed.

### App entries left Android showing one app (2026-12-11)

The maintainer switched F-Droid on in the helper and opened it from its entry. From F-Droid,
Android's Home button did not lead back to Android's launcher, and the Waydroid icon seemed to
crash at once.

- **The cause.** An entry runs `waydroid app launch <package>` (`waydroid app intent` for its "App
  Settings" action), which sets `waydroid.active_apps` to the app's package. Without
  `persist.waydroid.multi_windows` (off here), `hardware/waydroid`'s hwcomposer then shows one
  window for that app only (`non_compositing_single_window_mode`). Home brought Android's launcher
  (task 9) to the front, but it had no window: F-Droid's window kept its last picture ("Frozen card
  org.fdroid.fdroid#16"), and each touch on it moved Android's focus back to F-Droid. This is
  likely why UBports hides the per-app entries ("semi-broken per-app launchers", above).
- **The Waydroid icon did not crash.** Each tap ran `waydroid show-full-ui`, and the hwcomposer
  made the full window (`creating toplevel task=0 app=Waydroid`); the two `Failed with code: -1` are
  the status bar refresh Android refuses (W1). F-Droid was Android's top app, so the full window
  showed the same F-Droid screen, and the tap's process ended within a second. Ten seconds later
  the F-Droid entry was opened again, back to one app. Through Lomiri (`lomiri-app-launch
  Waydroid`) with Android in the full window, the window stayed, 1 and 5 s after.
- **Fixed on the phone without a change:** one `waydroid show-full-ui`, then Android's Home
  (`input keyevent KEYCODE_HOME` in the container) showed the launcher.
- **The fix, in the fork (3.5.1).** The helper's entries run `src/open-app.sh` (by the click's
  `current` folder, which outlives a version) instead of `waydroid app`: it runs the same
  `waydroid app` command, then `waydroid show-full-ui`, so the app opens on top of Android's full
  window. With Android stopped, `waydroid app` starts and hosts the session as before, and a watcher
  in the same unit switches to the full window once `waydroid.active_apps` names the app. The
  helper rewrites its existing entries when it starts. Commit `da1a9b4`, pushed to the fork's
  `giuliac` branch on 2026-12-11; not published.

Tested on the phone with 3.5.1 installed: the F-Droid entry rewritten at the helper's start (both
`Exec` lines); launched with `lomiri-app-launch` with Android running, F-Droid shown and
`active_apps` `Waydroid`; with Android stopped, Android up in about 5 s, F-Droid's window at
18:38:23.8, the full window at 18:38:26.3; Home then showed Android's launcher both times.

## Status and next steps (2026-12-10)

Working, on the phone, from the images `build.sh` makes (no file of the system image changed, no
overlay file):

- Android 16 (LineageOS 23.2, security patch level 2026-12-01, 64-bit only, no Google apps) in a
  Lomiri window, opened by the Waydroid icon; touch; boot in about 15 seconds.
- The GPU: Adreno 750 with the vendor's driver, buffers from the host's allocator.
- Haptics (the host's vibrator) and the IR emitter (the host's `IConsumerIr`).
- Sound out and in through PulseAudio, at Ubuntu Touch's media volume (build 13); the network over
  Wi-Fi and mobile data.
- Deep sleep with Waydroid running (W6); sensors through `waydroid-sensors`.
- Hardware video decoding and encoding (Qualcomm's Codec2 store, with its spec in build 17);
  location from Ubuntu Touch's GPS (the GNSS bridge, build 16).
- 120 Hz to the panel, rotation, the camera cutout outside Android (W4).
- Both cameras, photos and video up to 60 fps, shared with Ubuntu Touch's camera one at a time
  (W5).
- Waydroid's app entries in Lomiri's app drawer (`waydroid.*.desktop`), written by Waydroid's user
  monitor.
- Files in and out of Android with `adb`, from the phone and from a computer (W7).

Bluetooth and NFC are off in Waydroid's Android (build 9, the W1 leftovers section above); both
stay Ubuntu Touch's.

Known problems, not yet looked at:

| Problem | Seen | Weight |
| --- | --- | --- |
| `service list` and plain `dumpsys` hang in the phone's own Android container: PulseAudio hosts the vendor's Bluetooth audio service but reads no binder calls | always, with or without Waydroid | debug tools only so far; the health HAL's updates to PulseAudio pile up (a stage 4 audio item) |
| `show-full-ui` logs `Failed with code: -1` twice (the status bar hack, refused) | every start | log noise only |
| `id.waydro.server.WayDroidService` fails to load at boot | every boot | upstream's, harmless |
| The host's camera provider aborts at each `waydroid session stop` | every stop | Ubuntu Touch's camera recovers in 3 s; one in use at that moment is cut off |
| Build 16 needs the GNSS bridge running when Waydroid starts | every session | Android waits at boot without it; the bridge's user unit starts with every session (image `5ac543f4...`) |
| Android's alarms do not wake the phone | always | an alarm clock app in Waydroid would not ring from sleep |

The next steps, in this order, each ending with a dated section:

1. **W1 leftovers.** Done the same day (the section above): Bluetooth and NFC off; the
   `service list` hang is PulseAudio's, not Waydroid's.
2. **W2, sound and network.** Done the same day (the W2 section above), with build 13.
3. **W6.** Done the same day (the W6 section above): power, sensors, hardware codecs, location.
   Left: a night's battery measure with Waydroid installed.
4. **W4, display.** Done the same day (the W4 section above); both bars kept.
5. **W5, camera.** Done the same day (the W5 section above).
6. **W7, an optional install.** Done the same day (the W7 section above): OTA channels, tested
   over the USB network; publishing them with v0.1.0-alpha.4 is the maintainer's step.
7. **W8, sharing.** The inventory and a first order: the W8 section above (2026-12-10). The
   candidates as first listed:
   - Waydroid's vendor tree and device tree: `lineage-sdk/0001` (the window without a frame),
     `device_waydroid_waydroid/0001` (gralloc4 hosts, host IR and vibrator), `0002` (Bluetooth and
     NFC left to the host), `0003` (a fixed volume, a PulseAudio media role), `0004` (underruns),
     `0005` (a host's Qualcomm Codec2 store in the container, with its target's spec), `0006` (a
     GNSS HAL from the host),
     `hardware_waydroid/0001` (the media role) and `0002` (the playback buffer, a plain bug fix),
     `vendor_extra/0001` (`hostaidls.conf`), the rebased `system/core` 0020 (ashmem, after the
     memfd seals check of 2026-08-19).
   - AOSP or Waydroid: `hardware_interfaces/0001` (`prefer32`, 64-bit only products);
     `external_minigbm/0001` (the Mesa wrapper without Mesa); `frameworks_base/0001` and
     `packages_apps_Settings/0001` (media output and the Sound page without Bluetooth).
   - UBports: the GNSS bridge (`waydroid-gnss-bridge.py`), useful to every Halium 13 and later
     port, next to `waydroid-sensors`; python3-gbinder's three faults (null objects, negative
     numbers, death notifications).
   - UBports' `waydroid` package: call `showFullUI()`/`showApp()` instead of the status bar hack;
     a "Stop Waydroid" entry of its own, as Waydroid Helper adds;
     declare the AIDL allocator on gralloc4 hosts (then our switch goes off); a writable pre-installed
     image path on Ubuntu Touch.

   Drafts only, as in stage 7, each claiming only what was tested here.
