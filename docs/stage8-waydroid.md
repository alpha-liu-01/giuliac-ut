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

## Roadmap

Each step ends with a dated section here. A step that writes to the phone waits for the maintainer's
OK.

- **W0. Feasibility** (this section, 2026-12-09): done, by reading. Images are the missing part.
- **W1. First start, with the Pixel Fold port's images.** Copy them to the phone, `waydroid init` with
  them, start a session. Check: the container starts, Android's UI shows in a Lomiri window, touch
  works, the GPU is used (Adreno, not software), the journal and kernel log stay clean (no GPU page
  faults). Undo: `waydroid` data in `/var/lib/waydroid` and `~/.local/share/waydroid`, and the images.
- **W2. Sound and network.** Android's sound through PulseAudio (with felix's drop-in if needed); apps
  online through Wi-Fi and mobile data; no change to Ubuntu Touch's own networking or MMS.
- **W3. Our own images.** Make space, build from upstream's branch, compare with felix's images on the
  same checks. From here on the port's images are the reference.
- **W4. Display.** The refresh rate (the panel's 120 Hz), rotation and the camera cutout; Android apps
  next to Lomiri's own apps, and next to UTDeck's games (the GPU and memory shared, and the "game in
  front" service of stage 3).
- **W5. Camera.** Find out whether the QTI provider serves two camera services. If not, a small
  switching service as felix's, so that Ubuntu Touch's camera app and Waydroid apps each get the
  cameras while they are open.
- **W6. The rest of the hardware.** GPS, sensors, vibration, video decoding and encoding, Bluetooth
  audio from Waydroid, suspend with Waydroid running and deep sleep afterwards.
- **W7. An optional install.** Not in the release images (they would grow by about 1.5 GB): a script,
  as felix's `felix-waydroid-setup`, that downloads the images, checks them and runs `waydroid init`;
  a section in `INSTALL.md`; the images published next to a release, without Google's apps.
- **W8. Sharing.** What the port changes for Waydroid, sorted as in stage 7: anything general to
  UBports' `waydroid` package or to upstream Waydroid.

## Decisions for the maintainer

1. **W1 with the Pixel Fold port's images first**, or straight to our own build (W3)?
   Recommendation: felix's images first. They answer "does it start and draw here" in an hour, and
   their build has the same patches our own would.
2. **Disk space for the build** (W3): about 300 GB on the build computer.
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
EPERM" (SupeChicken666, 2026-03-01). The 2026-12 security update (b/498720726) added a seals check to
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
