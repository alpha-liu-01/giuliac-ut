# Stage 9: addons for other Ubuntu Touch devices (roadmap)

Written 2026-12-22, on the maintainer's idea: on Droidian, the graphics work, the Android apps and
the external desktop of two phones ended up as three addons that other Droidian phones can install
([droidian-graphics-addon](https://github.com/alpha-liu-01/droidian-graphics-addon),
[droidian-android-addon](https://github.com/alpha-liu-01/droidian-android-addon),
[PocketDesk](https://github.com/alpha-liu-01/pocketdesk)). Can this port's similar work follow the
same rule on Ubuntu Touch 24.04-2.x: first the graphics paths for any Adreno device, then an
Andromeda-like integration of Android apps?

This began as a plan. The steps done since have dated sections below, up to a first package of each
addon (2026-12-22). The graphics addon's drivers have run on the Ace 5; the Android addon's package has not
been on a phone yet.

## The answer

**Yes, both are feasible, but not by copying the Droidian packages.** Three things differ, and they
set the order of work:

1. **There is no `apt install` to lean on.** Ubuntu Touch's root filesystem is read-only, and an
   update replaces it whole. The addons need another way onto the phone, and that comes first (A1).
   The parts exist: Ubuntu Touch ships systemd's system extensions, and stone-ut already swaps
   rebuilt libraries safely at boot.
2. **The graphics addon splits in two.** The GPU drivers (Vulkan, desktop OpenGL) depend on nothing
   in Lomiri and can work on many devices. The compositor fixes are rebuilt copies of Ubuntu Touch's
   own libraries, each valid for one exact build. They need rebuilding after updates, and UBports does
   not merge AI-generated changes (below), so the addon has to carry them itself.
3. **The Android addon should build on Waydroid, not on Andromeda.** UBports is adding the same
   features to Waydroid itself, and Lomiri's side already recognises Waydroid's app windows. What to
   take from Andromeda and the Droidian addon is the vendor detection, the VNDK libraries and the
   missing integrations.

Reach: at least 12 of the 54 devices on UBports' 24.04-2.x daily channel have an Adreno that Turnip
supports, and at least 8 of the 24 on its stable channel. Our drivers have run on three GPUs so
far, all on kernel 5.4 or later; most of those devices have older kernels.

## Terms

- *Addon*: a set of files a user adds to an installed Ubuntu Touch, with no new system image.
- *Overlay*: the files a port adds when its image is built (`overlay/` here).
- *System extension (sysext)*: systemd's way to add files to a read-only `/usr`. A folder or image
  is laid over `/usr` at boot (`systemd-sysext merge`) and taken off again (`unmerge`), with the
  root filesystem unchanged.
- *Bind mount*: showing one file in place of another, until unmounted or rebooted.
- *Hash gate*: a rebuilt file is used only if the file it replaces has the exact SHA-256 it was made
  for. Otherwise the system's own file stays.
- *OTA*: UBports' update over the network, which replaces the root filesystem.
- *Turnip*: Mesa's Vulkan driver for Adreno 6xx and later. *Zink*: Mesa's OpenGL on top of Vulkan.
  *KGSL*: Qualcomm's kernel driver for the GPU, which Halium kernels have.
- *Vulkan loader*: the `libvulkan.so.1` programs link to, which finds the installed drivers.
- *Andromeda*: FuriLabs' fork of Waydroid, with each Android app in a window of its own.
- *VNDK*: the Android libraries a vendor's code was built against, numbered by Android version (30
  is Android 11, 34 is Android 14).

## How it was checked (2026-12-22)

- The three addons, stone-droidian and spacewar-droidian, and stone-ut, UTDeck and dolphin-ut, were
  read from their local repositories.
- The phone was read only: package versions, mounts, the list of writable folders, systemd, the
  Vulkan library, Waydroid's tools. Nothing was written to it.
- UBports' merge requests, branches and channel list, UBports' device pages, and Waydroid's GitHub
  repositories were read online.

## What Droidian gave us, and what Ubuntu Touch has instead

| On Droidian | On Ubuntu Touch 24.04-2.x | Consequence |
| --- | --- | --- |
| `apt install` of a meta-package, pinned above Droidian's builds | `/` is mounted read-only and replaced by each OTA | another delivery (below) |
| phoc, wlroots and phosh, patched | Mir 1.8.3, qtmir, `mir-android2-platform`, qtubuntu and Lomiri | other patches; this port has them |
| Debian's Vulkan loader finds Turnip by its ICD file | `libvulkan.so.1` is `libvulkan1-hybris`: a bridge straight to the vendor's Android driver. It looks for no other drivers | the Droidian Turnip package cannot just be dropped in: the addon brings its own loader |
| Zink from Debian's Mesa | Mesa 24.0.9 (UBports' build) | the addon brings Zink too; UTDeck's build exists |
| Refresh rate through Qualcomm's HIDL `display.config@2.0` | the same service on older vendors (stone-ut's `display-service.py`), AIDL on this phone (`display-config.py`) | one service with two back ends |
| GNOME Settings panel, phosh tile, GNOME Software plugin | System Settings, Lomiri's indicators, the OpenStore | not portable; the Waydroid Helper fork is the start of a replacement |
| Andromeda | UBports' Waydroid 1.6.3 | build on what is there |

## Delivery: how an addon gets onto the phone

### What the phone offers

Read on the Ace 5:

- systemd 255 with `systemd-sysext`. Its service is disabled, and `/etc/extensions` and
  `/var/lib/extensions` do not exist on the read-only root.
- The kernel has overlayfs and EROFS built in, which sysext needs.
- `/etc/systemd/system` is kept on userdata, so a unit put there is still there after a reboot.
- `/userdata`, `/var/lib/waydroid` and `/opt/click.ubuntu.com` are on userdata too.
- Nothing is mounted below `/usr`. That matters, because a sysext hides such mounts.

### The proposal: added files by sysext, replaced files by hash gate

- **Files Ubuntu Touch does not have** (Turnip, the loader, Zink, services, D-Bus policies) come as
  a sysext. systemd's manual says extensions should only add files the base system lacks.
- **Files that replace Ubuntu Touch's own** (Mir, qtmir, the Qt plugins, Xwayland) are bind-mounted
  one by one, behind a hash gate. stone-ut does this at every boot (`display-setup.sh`): after a
  system update the stock file is used, and the journal says why.
- **One boot unit**, in `/etc/systemd/system`, ordered before Lomiri. It links the extensions from
  userdata into `/run/extensions`, merges them, then does the bind mounts.
- **Groups that belong together switch together.** Example: Xwayland's flips for opaque windows need
  Mir's `mir1-0002`. If one file of a group fails its gate, the whole group stays stock.
- **A boot guard.** If Lomiri has not come up after two boots in a row, the unit mounts nothing on
  the third. A bad addon then costs two reboots, not a reinstall.

sysext alone is not enough. Its version check compares `ID` and `VERSION_ID` with `os-release`,
which says `ubuntu` and `24.04` on every 24.04 build, so it would lay an old Mir over a new one.

### Three ways to use the same files

| For | How |
| --- | --- |
| A user on an installed Ubuntu Touch | an installer that copies the files to userdata and adds the boot unit, and an uninstaller |
| A port maintainer who builds images | the same files as an overlay, checked by hash at build time, as `tools/build-rootfs.sh` does now |
| Everyone | upstream, where it is still open to us (see "Upstream, since December 2026"). Each fix that lands there is dropped from the addon |

giuliac-ut then becomes a user of the addons through a lock file, as stone-droidian did
(`stone-droidian/docs/roadmap-07-addons.md`).

## Addon 1: graphics

### What goes in

| Layer | What | Works on | Tied to a system build? | Source |
| --- | --- | --- | --- | --- |
| **1. Drivers** | Turnip on KGSL (Vulkan), Zink (OpenGL 4.6), the Khronos loader, a `zink-run`-like command | Adreno 6xx and later | no | UTDeck's `tools/mesa-build`; the Droidian addon's Turnip package |
| **1. Drivers** | GPU governor (`mod_percent`), a report tool | Adreno on KGSL | no | droidian-graphics-config and -tools |
| **2. Compositor** | texture crash fixes, minimize abort, screen capture leak, log noise | every device | yes | qtmir 0001 to 0003, mir1 0001 and 0006, mir-android2-platform 0003 |
| **2. Compositor** | the present-fence wait that held stone at 60 fps | Qualcomm composers; seen on a video-mode panel | yes | stone-ut's mir-android2-platform 0001 |
| **2. Compositor** | refresh rate: a live switch, apps at the panel's rate, the slider in System Settings | panels with more than one rate, on Qualcomm's display config service | partly | mir-android2-platform 0001 and 0002, qtubuntu 0001, the two services |
| **3. X11** | Xwayland on the GPU with DRI3, flips, landscape, lower resolutions | Halium devices; needs parts of layer 2 | yes | xwayland 0001 to 0006, mir1 0002 to 0005, qtmir 0004 and 0005 |

Left out: UTDeck's own hooks (xwayland 0007 and 0008, the `Performance1`, `Boost1` and
`DisplayTiming1` services), the rebuilt Qt WebEngine (185 MB, and new with each UBports update),
thermal profiles, and everything in stage 7's list F.

**Who gains from what.** On Droidian, layer 1 is the headline, since any Debian program can use it.
Ubuntu Touch has fewer such programs: Lomiri and its apps use the vendor's OpenGL ES, and UTDeck and
dolphin-ut carry Turnip builds of their own. Here layer 2 is what most people would notice. Layer 1
still goes first, because it is the safest and proves the delivery.

### Which devices

- **GPU:** Turnip supports Adreno 6xx, 7xx and 8xx. Ours has run on the 619 (kernel 5.4), the 642L
  (5.4) and the 750 (6.1). Adreno 5xx and older get only the parts that are not Turnip.
- **On the 24.04-2.x stable channel:** Fairphone 4 (`FP4`, 619), Fairphone 5 (`FP5`, 643), Nothing
  Phone (1) (`Spacewar`, 642L), OnePlus Nord N10 (`billie`, 619L) and N100 (`billie2`, 610), F(x)tec
  Pro1 X (`pro1x`, 610), Poco X3 (`surya`, 618) and the Redmi Note 9S family (`miatoll`, 618).
- **On daily only:** OnePlus 6 (`enchilada`, 630), Pixel 3a (`sargo`, 615), Poco M3 (`citrus`, 610)
  and Redmi Note 7 Pro (`violet`, 612). Daily also has `redfin`, `pong` and `salami`, whose chips
  should have a 6xx or 7xx, but UBports' pages gave no GPU for them.
- **Older kernels are the main open question.** By UBports' pages, only the Fairphone 5 and the Nothing
  Phone (1) have a 5.4 kernel. The Fairphone 4 and both Nords have 4.19, the Poco X3 4.14 and the
  Pixel 3a 4.9 (the others were not read). Our Turnip was never run on a kernel before 5.4, so the
  reach above is what the GPUs allow, not what is proven.
- This phone and stone are not on UBports' channels: they use their own images.

### Overlap with UBports' own work

- **Xwayland on the GPU is coming upstream.** UBports' new `xwayland` package (24.1.10, merge
  request !1, open) has a libhybris backend, and Lomiri !384 (opened 2026-12-22) turns GPU drawing on
  by default. Both target the next version, not 24.04-2.x.
- **But not yet for Turnip or Zink.** Its patch offers clients `drihybris`, libhybris's own
  extension. Mesa needs DRI3, which our `xwayland-0002` provides. Searched in the patch, not run. We
  cannot offer them our patch (next section), so the addon ships its own Xwayland on 24.04-2.x, which
  their package does not target.
- **qtmir's `main` is about to drop Mir 1** (!199, open), so our Mir 1 patches end with 24.04-2.x.
  Layer 1 does not depend on Mir's version in that way, but how it presents under Mir 2 must be
  checked.
- **24.04-2.x moves too.** Its qtmir has had a new fix since the build our patches were made for
  (`59ab0573` against `418ba723`), so our qtmir copies would already fail their gate on such an
  image.

### Upstream, since December 2026

UBports labels merge requests "AI-generated Content (do not merge)". Read on 2026-12-22:

- **Three of ours have it:** qtmir !192 and !193, and adbd !12. In all of UBports' projects 17 merge
  requests have it, and none of those was merged.
- **The others of ours do not, so far:** adbd !13, usb-moded !28, the kernel's !13 to !15 and
  mir-android2-platform !21. They are open without a decision.
- **One fix got in:** the ofono ringback fix (!30). A UBports developer reviewed it, asked for a
  change, and merged it by hand on 2026-12-14 as `cc1011f`, because it was trivial and clearly right.
- No written rule was found in UBports' documentation. The label has no description.

What this means here:

- **Plan as if layer 2 stays ours** for the life of 24.04-2.x. Rebuilding it for a new release must
  then be one command, not an afternoon.
- **No new merge requests of ours to UBports.** Bug reports with a cause and a measurement can still
  help them write a fix of their own. The maintainer writes and sends those.
- **The origin of a change is never hidden** to get around the label.
- Waydroid, mer-hybris and Ayatana are separate projects. Our requests there have no such label.

## Addon 2: Android apps

### Why Waydroid and not Andromeda

- Lomiri's side is made for Waydroid. qtmir !156 ("Improve Waydroid multi-window support", merged
  2026-09-01, and in the qtmir on this phone) authorizes Waydroid's compositor by its
  `Waydroid.desktop` hint and gives each app's connection an application of its own.
- Waydroid 1.6.3 as UBports ships it already has a notification service, the host's AIDL cameras,
  gralloc5 and Android 16 support.
- The same people work on both ends, and this port's Android changes are already offered there (W8).
- Replacing the packaged Waydroid with a fork would mean fighting every system update.

### Andromeda's features, and where each stands

| Feature | On Ubuntu Touch now | Work for the addon |
| --- | --- | --- |
| Each Android app in its own window | qtmir ready; the images have the compositor side (`task_streams`); off by default, app entries hidden as "semi-broken" | **try it first** (W1): it decides how close to Andromeda this gets |
| Android running on its own, not inside an app | open: UBports `waydroid` !39, a user service, for the next version | use !39's design; the helper starts and stops the service |
| Notifications | Waydroid's service passes them to the desktop's notification server; not tested with Lomiri | test, then fix what Lomiri lacks |
| Clipboard | open: !37, through content-hub, for 24.04-2.x | test and report there |
| Shared folder | nothing; `adb` only (stage 8, W7) | port `andromedafs` |
| Media controls | nothing | Andromeda's bridge as a user service |
| Camera, sound, sensors, sleep | working on this phone (stage 8) | detection for other vendors |
| Location | this port's GNSS bridge | goes in as it is |
| Hardware video | Qualcomm's HIDL codecs in this port's image; AIDL codecs in !38 (open) | detection (below) |
| Settings, app list, install | the Waydroid Helper fork | grow it: install an APK, remove an app, autostart |
| Quick switch | the helper's "Stop Waydroid" entry | an indicator, later |
| Android apps in the app store | nothing | leave out: F-Droid in Android does this |

### One image for every phone

The Droidian addon solved the hard part: `andromeda-autoconfig` reads the phone's vendor before
Android starts and writes an overlay for a generic image. On Ubuntu Touch the result can go into
`/var/lib/waydroid/overlay`, which Waydroid mounts already and which is kept on userdata. This addon
may therefore need few files in `/usr`, or none.

Still to do for it:

- **AIDL vendors.** It handles HIDL cameras, HIDL codecs and AIDL vibrators, but not AIDL cameras.
  UBports' Waydroid declares the host's AIDL HALs itself (patches 0009 to 0012). So the addon handles
  HIDL and Qualcomm's codecs, and leaves the rest to Waydroid.
- **Two images, not one.** Phones without 32-bit ARM, as this one, need `arm64_only`; the others
  need `arm64`. The Droidian addon's image is `arm64`.
- **Older vendors.** The compat packages cover VNDK 30 and 34. That fits the Fairphone 4 and 5 and
  the Nothing Phone (1), all Android 11. Android 9 and 10 vendors would need new ones; until then
  those devices stay on Waydroid's own images, which the helper still installs.
- **Host fixes.** Android's start resetting device nodes, BFQ crashes and the camera provider after
  a session restart were found on Droidian. Which of them happen on Ubuntu Touch is not known.

The images stay as they are now: downloaded by `waydroid init` from OTA channels, never with
Google's apps.

## Roadmap

Each step gets a dated section here. Steps that write to a phone wait for the maintainer's OK.

**A. The base**

- **A1. Delivery, by hand. Done 2026-12-22**, except the reboot. On the Ace 5, a small extension
  from `/run/extensions`, merged and unmerged in the running system; nothing stays after a reboot.
  *Done when:* it works, Lomiri and Halium's container do not notice, and AppArmor logs nothing new.
  *If it fails:* everything by bind mounts, with units and policies placed from `/etc`.
- **A2. Delivery at boot.** The boot unit, the hash gate with groups, the boot guard, the installer
  and uninstaller.
  *Done when:* it survives a reboot, a wrong hash leaves the stock file, a deliberately broken addon
  recovers by itself, and uninstalling leaves nothing. Surviving an OTA needs a phone on UBports'
  channels (A3).
- **A3. A second phone.** Without one, "any device" is a guess: both Droidian addons changed when
  they reached their second phone.

**G. Graphics addon**

- **G1. Drivers.** One Mesa build recipe shared with the Droidian addon and UTDeck, the loader in
  the addon's own folder, a run command, the report tool.
  *Done when:* `vkcube` and an OpenGL 4.6 program run on both phones, and Lomiri's own graphics are
  unchanged. A tester with a 4.19 phone (the Fairphone 4 first) settles the kernel question.
- **G2. Refresh rate and governor. Done 2026-12-23** (below): the slider works on the Phone (1), its service on both. One service with HIDL and AIDL back ends and a neutral D-Bus
  name in place of `io.giuliac.Display1`.
  *Done when:* the rate can be read and set on both phones, and a phone without the service shows no
  slider.
- **G3. Compositor fixes**, as gated groups, built for the stable 24.04-2.x release only. First
  compare the stable image's libraries with the builds our patches were made for. One script then
  takes a new release, rebuilds every patched library and writes the new hashes.
  *Done when:* measured frame rates and the crash tests of stage 3 pass on both phones, and an
  unknown build falls back to stock.
- **G4. X11 on the GPU. Built 2026-12-22** (below); works on the Ace 5 from memory and installed on the Phone (1). With
  this port's Xwayland (DRI3), as one gated group with its Mir and
  qtmir parts.
- **G5. Release.** Porting guide and `AGENTS.md` (`addons/graphics/docs/porting.md`, `addons/graphics/AGENTS.md`)
  and licences: done 2026-12-22. First installation on an untouched
  24.04-2.x: the Phone (1), 2026-12-23, X11 included. Its own repository: 2026-12-23. Open: giuliac-ut switches to it.

**W. Android addon**

- **W1. App windows. First run 2026-12-22**; rotation and Back are done, the full window and the app
  icons are open. On the Ace 5, `persist.waydroid.multi_windows` on, with the installed qtmir. Check
  opening, closing, switching, the keyboard, rotation, Android's Home, and the helper's entries
  (`open-app.sh` must not switch back to the full window in this mode).
  *Done when:* we know what is broken, and whether it belongs in the image, qtmir or Waydroid.
  This needs nothing from A or G, so it can be done any time.
- **W2. Session and integration.** The user service, notifications, clipboard, shared folder, media
  controls; the helper's settings to match.
- **W3. Generic images and detection.** Stone's generic build profile brought into this port's
  image build, for `arm64` and `arm64_only`; `autoconfig` for Waydroid's overlay.
  *Done when:* this phone's hardware support (stage 8) works from the generic image alone.
- **W4. The second phone**, with VNDK 30.
- **W5. Release**, as G5, with the images' OTA channels. The installer was made on 2026-12-22; it waits
  for W4.

**Order:** A1, A2, G1, then a second phone (A3) before G2 and G3. W1 early, beside them, because its
result can change the Android plan.

**Later:** the external desktop (PocketDesk). Its phone side is a GNOME Shell beside phosh.
Lomiri has a desktop mode of its own, so this needs its own study.

## A1, 2026-12-22: the delivery works by hand

On the Ace 5, with the maintainer's OK. A small test extension was kept in `/tmp` (memory only), linked
from `/run/extensions`, merged and unmerged several times while Lomiri was running.

**What worked while it was merged:**

- The version check: an extension marked `26.04` was refused, one marked `24.04` was merged in 30 ms.
  Only `/usr` was overlaid.
- A program run as the normal user, and a library loaded by name and by path.
- A systemd unit in `/usr/lib/systemd/system`, after `systemctl daemon-reload`.
- A D-Bus policy, after `systemctl reload dbus`: root could take the name, the normal user could not.
- The system's own things, unchanged: a libhybris EGL program, `sudo`, `ping`, and a confined click
  app (the calculator).

Lomiri, the system compositor, D-Bus and Halium's container kept the same processes throughout. The
calculator logged the same 10 AppArmor denials with and without the extension, so none are new.
After unmerging, nothing was left.

**Two rules for the addons came out of it:**

1. **Merge first, then bind.** A bind mount below `/usr` made before the merge is hidden by it, and
   the stock file shows again. Made after the merge, it works. The boot unit has to keep that order.
2. **An addon never contains `/opt`.** systemd would then overlay `/opt` as well, and the click apps
   are mounted below it.

**Not tested, so left for A2:** an extension kept on userdata, merging at boot, Halium's or Waydroid's
container starting while one is merged, a reboot, an OTA.

## W1, 2026-12-22: each Android app in its own window

On the Ace 5, with the maintainer's OK and the installed images. **Android apps in Lomiri windows of
their own are usable. Rotation, the Back gesture and the full Android window need work.**

**How it was turned on:** `persist.waydroid.multi_windows` and `persist.waydroid.task_streams` set to
`true` inside Android, then a restart of Android, since both are read only at its start. Android ran
under a user service of its own, not inside an app, as UBports' !39 plans. Apps were opened through
UBports' entries (`waydroid.<package>.desktop`). Afterwards both settings were put back to unset and
Android was stopped.

**Works** (Android's Settings and Calculator; the first four seen by the maintainer):

- Switching between Android apps and an Ubuntu Touch app, with the right content and touch.
- Typing: the keyboard comes up and nothing looked wrong.
- Closing one app from the switcher leaves the other usable.
- Nothing from Android shows over the lock screen.
- Opening an app again does not make a second window. Android's Home key breaks nothing. (Corrected the
  same day: this first said the window comes back too, but only Android's side had been checked. See
  the second build below.)
- Android's Back key on an app's first screen closes its window, as it should.

**Open:**

1. **Rotation.** With the phone on its side, Android turns to landscape by its own sensor, but Lomiri
   keeps the window upright, because Waydroid writes `X-Lomiri-Supported-Orientations=portrait` into
   every entry (`tools/services/user_manager.py`). The wide picture is cut off and wallpaper fills the
   rest. *Where:* Waydroid's tools and our settings. *Fix to try:* allow every orientation in the
   entries, and turn off Android's own rotation in this mode, so that only Lomiri decides. The
   hwcomposer already has code to follow a window that changes orientation. Not tried.
2. **No Back gesture** (found by the maintainer). See below.
3. **The Waydroid icon shows no full window** in this mode. The hwcomposer creates it, and it is gone
   within half a second, about when `waydroid show-full-ui` ends. Whether that is due to this mode is
   not known: the comparison in normal mode ran while the phone was locked, so nothing could be seen.
4. **The helper's app entries** must not be used in this mode: `open-app.sh` switches back to the full
   window. It needs a case for it.

### The Back gesture

- Lomiri takes the outer 56 px on both sides (`edge-drag-width`, 2 grid units): the launcher on the
  left, the app switcher on the right.
- Android listens for Back in the outer 94 px, but in this mode it never sees the touch. The
  hwcomposer sends each touch straight to the app's task (`injectTaskTouch`), past Android's gesture
  code. Android's navigation bar is not part of an app's window either.
- **Lomiri's shell has no gesture on the bottom edge.** Android already tells its apps to keep
  controls out of it, because its Home gesture starts there, and Home has no use when each app has a
  window.

**Proposal: a short swipe up from the bottom edge is Back.** It goes into the hwcomposer's touch code:
a touch that starts in the bottom strip is held; moving up far enough sends Android's Back key, and
anything else is passed on to the app as an ordinary touch. Only for app windows; the full Android
window keeps its own gestures. Lomiri is not changed, so it works the same on every device.

Against the others: a three-button bar takes 151 px from every app for one useful button. Changing
Lomiri's right edge means patching the shell and losing its quick switch to the last app.

Still to settle by trying: the height of the strip, some feedback when Back fires, and the keyboard,
which covers the bottom edge while it is open.

**Built and installed for a test, 2026-12-22**, with the maintainer's OK. The patch is in
`tools/waydroid/patches/giuliac/hardware_waydroid/`, so the next image build picks it up.

- *Built alone.* `tools/waydroid/build-hwcomposer.py TREE SRC OUT` compiles only the hwcomposer, in 7
  seconds, without changing the Android tree. From the commit the installed image was built from
  (`2341e57`), it gave the installed file bit for bit.
- *Installed* as `/var/lib/waydroid/overlay/vendor/lib64/hw/hwcomposer.waydroid.so`. The image is
  unchanged; deleting this file and restarting Android undoes it.
- *Settings:* the strip is 32 dp high (112 px), and Back needs 40 dp upwards.
  `persist.waydroid.back_swipe_dp` changes the strip, and 0 turns the gesture off.
- *Checked with simulated touches* in Android's Settings: the swipe goes back one page each time and
  closes the app from its first page. A short swipe, one brought back down, a sideways one, a tap and
  ordinary scrolling are not Back, and taps in the strip still reach the app.
- *Rotation, for the same test:* Android's auto-rotation off, and the entries of Settings and
  Calculator allow landscape. Waydroid rewrites the entries at each start of Android, so a lasting fix
  has to go into its `user_manager.py`.

**The maintainer's first try, 2026-12-22:** Back "works great", also with the phone sideways, and
rotation works most of the time. Two things to fix:

- **Rotation got stuck once.** The Calculator stayed in landscape for 40 seconds (14:42:07 to 14:42:47)
  and came right after a few more tilts. The log has no upright size from Lomiri in that time. The
  hwcomposer drops a new size, without logging it, if the window is not the active one at that
  moment. That is the suspect, not proven: it needs a build that logs every size it is offered.
- **Back on an app's first page is not consistent.** Settings ends itself there, so its window closes;
  the maintainer took that for a crash, but the crash log is empty. The Calculator is only moved to
  the background by Android, as newer Android versions do for most apps. Its window stays in Lomiri
  with a frozen picture, and the next touch brings it back. Seven swipes in a row did just that.

**The second build, 2026-12-22**, installed the same way (patch 0003, and a first try at the
rotation), with the maintainer's OK:

- **Back on the first page leaves the app.** If Android moves the app to the background after the
  swipe, the hwcomposer asks Lomiri to minimize its window, and the app before it comes to the front.
  Checked with simulated touches: the Calculator was left and brought back from the switcher three
  times, with its number still there. Lomiri kept the same process.
- **This depends on `qtmir-0003`.** Without that fix, Lomiri can crash when a window that minimized
  itself is brought back (stage 3, item 11). On a phone with UBports' own qtmir the addon must not
  minimize. To decide for W2: a check, or another way to leave.
- **Starting a running app from the command line does not raise its window**, minimized or not. qtmir
  asks for the focus only when Lomiri's own launcher or switcher opens the app, and Mir 1.8 gives a
  window no way to raise itself. So a tap on an Android notification will not bring its app up (W2).
- **Rotation:** a size that comes while the window is not active is now kept, and every size is logged.
  Not proven to be the cause: in this run Lomiri sent the size again with each activation.
- Not tried: leaving the only open app.

**Why the rotation sticks, 2026-12-22, 14:56.** The maintainer got Settings and the Calculator stuck in
landscape with the phone upright, and left the Calculator that way for a look. The log of every size,
next to Lomiri's own rotation log, shows it:

- A window in the background is told about the turn to landscape, and never about the turn back.
  Example: at 14:56:05 both apps got 2780 x 1192. At 14:56:10 the phone was upright again, and only
  the Calculator, in front, got 1264 x 2652. Settings came to the front at 14:56:32 and was given the
  old 2780 x 1192 with it.
- **The cause is in Mir 1.8.** It sends a size only if it differs from the one the app last *drew*
  (`WaylandSurfaceObserver::content_resized_to`), and at each activation it repeats the last size it
  *sent*. Waydroid's background windows keep a frozen picture and do not draw the landscape size, so
  the turn back looks like no change.
- **Then it keeps itself up.** Once the app has drawn the wrong size, qtmir takes that for the
  window's size (`MirSurface::resize`) and leaves out the next turn to landscape, and so the turn
  back after it reaches nobody. This is why it took several tilts to get out.
- The guess from the first try (a size lost in the hwcomposer) was wrong, and that code is gone.

**Fix (patch 0004, installed 2026-12-22 15:04; the maintainer: "rotation works now"):** once a card
has turned, the hwcomposer answers every size at once with the window geometry, which Mir takes for
the drawn size. Only for windows as wide as the screen, since Waydroid's authors found that
decorated windows shrink when they echo their size. The better place is Mir itself, a comparison
with the last size sent, but that would only help phones that get our Mir.

**Landscape for every Android app, 2026-12-22**, asked for by the maintainer:

- `patches/waydroid/0001` changes Waydroid's `user_manager.py`: with a window per app, every entry it
  writes allows portrait and landscape. Without it they stay portrait, because Android then turns the
  picture itself. `tools/build-rootfs.sh` applies it to the image.
- On the phone at first (replaced the same day, see the next section):
  `giuliac-waydroid-landscape.service` in `/etc/systemd/system` shows
  the patched copy (`/var/lib/waydroid/giuliac/`) in place of the packaged file, and only if that is
  the exact file the patch was made for. A first, small case of the plan for A2.
- Checked: both modes and an app installed later, with stand-in data; then a normal restart of
  Android, after which all 19 entries allowed landscape. Not checked: a reboot of the phone.
- Android's auto-rotation has to stay off in this mode. It is off now, and Android keeps the setting.

### App icons and the options, 2026-12-22

In window mode Waydroid hides its own icon and every app's entry, so nothing in the app list opens
Android. Installed on the phone at 15:50 with the maintainer's OK:

- `patches/waydroid/0003-app-entries-for-app-windows.patch`: in window mode the entries are shown,
  except those of Android's system apps. `X-WayDroid-Show=true|false` in an entry keeps the
  user's choice when Waydroid writes it again. Waydroid's list of system apps was missing Private
  Space, Gallery (Glimpse) and Music (Twelve), so the patch adds them.
- `patches/waydroid/0002-session-Support-running-as-a-systemd-user-service.patch` (UBports' !39 by
  TheKit): an icon starts Android first if it is off. Used only in window mode.
- `patches/waydroid/0004-app_manager-raise-the-window-of-a-running-app.patch`: opening an app that
  already ran, from anything but Lomiri's launcher, left its window in the background. Waydroid's
  launch command is over at once, so lomiri-app-launch thinks that the app is not running and does
  not ask Lomiri to show it. The command now sends that signal (`LomiriFocusRequest`) itself.
- Waydroid Helper 3.6.0 (the maintainer's fork): pages "Android options" (window for each app, start
  with the phone, notifications, Android's settings, version and IP address), one page per app (open,
  show in the app list, permissions and storage, remove) and installing an `.apk`.
- System Settings > Android (`overlay/system/usr/share/lomiri-system-settings/`): opens the helper, or
  says that it is not installed. Comes with the next image; so far rendered on the PC, and its link
  opened the helper on the phone.

Checked on the phone:

| Check | Result |
|---|---|
| Entries in the app drawer | the 7 installed apps, once each; Android's own hidden |
| Icon tapped with Android off | Android ready and the app's window up after 14 s |
| "Open" in the helper while the app runs | window comes to the front (since patch 0004) |
| Icon switch, on and off | entry follows, choice kept |
| Window for each app: off, start, on, start | only Waydroid's icon, then the 7 apps again |
| Notifications switch | Android keeps the value; the effect at the next start was not looked at |
| Start with the phone | its unit started Android by hand, 28 s with the 15 s wait; not a real reboot |
| Android's page for an app, the remove dialog (cancelled), the install page | open |

Not checked: a reboot, removing an app and installing an `.apk` through the helper.

| Droidian addon's option | Here |
|---|---|
| Android on and off, start with the phone | helper |
| Notifications | helper, from Android's next start |
| App icon switch, launch, remove | helper |
| Clear data, force stop | helper opens Android's own page for the app |
| Install an APK, version, IP address | helper |
| Shared folder | helper; Download can be written with build 18, the rest is read-only |
| NFC, wipe data, app store button, quick setting | open |

On the phone until the next image: `giuliac-waydroid-tools.service` in `/etc/systemd/system` replaces the
landscape unit. It shows a patched copy of all of Waydroid's tools (`/var/lib/waydroid/giuliac/`), and
only if the packaged ones are the exact version the patches were made for. The session unit is in
`~/.config/systemd/user/`. To undo it: `sudo systemctl disable --now giuliac-waydroid-tools.service`, then
delete both units and the folder.

### Shared folder, 2026-12-22

**The mount works:**

Android's shared storage (`~/.local/share/waydroid/data/media/0`) belongs to Android's media user (1023)
and its folders to Android's media storage app (10096 here), so Ubuntu Touch's user cannot open it. An
idmapped mount (a second view of a folder in which the owners are translated) solves this without
Droidian's FUSE program. Tested on the phone as root, in a private mount namespace on a small ext4
image in `/tmp`, with made-up files; nothing in Android's storage was changed.

- `mount --bind -o X-mount.idmap=...` works (kernel 6.1, util-linux 2.39.3). User and group 1023 and
  32011 trade places and all others stay: Linux refuses writes to files whose owner has no place in
  the map, so mapping 1023 alone is not enough.
- Ubuntu Touch's user can then read, append, create, move and delete, also in Android's folders.
  A file of root's with mode 600 stays closed.
- New files from Ubuntu Touch were read-only for Android's apps (umask 022). A default ACL on the
  folders (group may write, others nothing) fixes it: each side could then edit, move or delete what
  the other had made. Folders that exist already need the rule once.
- Limits: idmapped mounts need kernel 5.12, so phones on 5.4 need another way (FUSE). `/tmp` itself
  (tmpfs) cannot do it before 6.3.

**On Android's real storage it lost data, 2026-12-22 16:13.** With one test file in Download, a line
added from Ubuntu Touch was overwritten by Android's next write. Android reaches its storage through a
FUSE file system of its own (MediaProvider's `FuseDaemon`), which caches a file's size and contents
without a time limit and never hears of changes made below it. A file replaced from Ubuntu Touch
also kept its old contents for Android. The folder was switched off again at once, and only the test
file was affected.

**Second try, 16:16, with Download kept out of that cache** by a resource package for MediaProvider
(`config_supported_uncached_relative_paths`; ChromeOS shares its Downloads in a similar way):

- First result: Android refused every file in Download. The view was a copy of a shared mount and stayed
  in its group, so the second, writable mount for Download also covered Android's own Download. Fixed
  by making the copy private; Android's own mounts are then untouched.
- Then both sides read each other's changes at once, also for replaced files and files of 3 and 5 MB.
  But an append from Android still overwrote a line added from Ubuntu Touch. With the write-back
  cache the kernel keeps its own idea of a file's size, and that cache is for all of the storage.
- MediaProvider leaves it off only on ChromeOS (`ro.boot.container`). Setting that here is no option:
  `SystemServer` would then start a ChromeOS service whose class is not in this Android.
- The package was removed from the phone.

**What is on the phone now (helper 3.7.1): read-only.** `~/Android` shows all of Android's storage, to
open and copy; nothing can be changed there, so nothing can be lost.

- `waydroid-share.path` and `.service` run `/usr/libexec/giuliac/waydroid-share` as root when
  `~/.local/share/waydroid/shared-folder` comes or goes, and at boot. The helper only makes that file.
  The script opens everything below the home without following links.
- Checked: on and off within 0.2 s; right in 16 of 16 states after fast flips (systemd's start limit
  had to go, and the script looks again before it ends); writes refused in the top folder, Download,
  DCIM and Pictures; no mount left after switching off.
- The default ACL from the first version is still on Android's folders. It only lets Android's media
  group write to new files.
- Waydroid freezes Android while the screen is off, so commands sent to Android then wait.

**A writable Download, 2026-12-22, build 18** (log `waydroid-23.2-build18.log`, 2 min 37 s; build 17's
images are kept in `waydroid-images-build17/` on the build drive):

- `patches/giuliac/packages_providers_MediaProvider/0001`: Download is not cached, and no write-back
  cache while there is such a folder. Checked in the finished image, in the package's resources and in
  `libfuse_jni.so`'s code: a prebuilt MediaProvider would have made the next file a false promise.
- `patches/giuliac/device_waydroid_waydroid/0007`: `/vendor/etc/waydroid-share-download` tells the host so.
- The host's script makes Download writable only while that file is there. It can be seen only while
  Android's file systems are mounted, so `var-lib-waydroid-rootfs-vendor.mount` wants the service too:
  read-only until Android starts, then writable, and read-only again under an older image.
- The Back gesture and the rotation fix (`hardware_waydroid` 0003 and 0004) are in it; the
  `hwcomposer.waydroid.so` is byte for byte the one tested before, so its copy in Waydroid's overlay is gone.
- `build.sh` sets the build's user and host name, which were the build computer's.

On the phone since 16:31, with the maintainer's OK. Checked with test files, all removed: changes from either side are seen
at once and kept (one line after the other, ten in turn, replaced and emptied files, 3 and 5 MB, a
new folder), all else is read-only, and Android's own folders are not covered.

| Speed, Android's view | Pictures | Download |
|---|---|---|
| write, 1 MB blocks | 118 MB/s | 123 MB/s |
| write, 4 KB blocks | 15 MB/s | 17 MB/s |
| read | 1.7 GB/s (cached) | 305 MB/s |

- An image put in by hand leaves `system_datetime` and `vendor_datetime` in `waydroid.cfg` at the last
  download's. The helper then showed December 10, and `waydroid upgrade` could have taken an older
  published image for an update. Both are now set to `system.img`'s file time, which is what
  `make-ota.sh` publishes. Helper 3.7.2 reads the date from the image itself and says "installed by hand"
  when Waydroid's note is older.
- **Limit:** if an Android app keeps a file open for adding to it and Ubuntu Touch writes to the same
  file meanwhile, Ubuntu Touch's line is lost. Network drives behave the same way.
- Not checked: a reboot, whether Android's gallery notices new files, apps that map a file in Download
  into memory for writing (the kernel refuses that for uncached files before 6.6), and Back by hand on
  this image (the phone was locked).

The maintainer's own test of the shared folder and of Back on build 18 passed the same day.

### Icons in Lomiri's shape, 2026-12-22

Asked for by the maintainer: Android's icons were circles with a flat top and bottom. Lomiri cuts
each icon into its own rounded shape, 8 wide by 7.5 high, and crops the picture to fill it
(`Drawer.qml`, `PreserveAspectCrop`). Native icons are whole squares; Waydroid's service in Android saved
finished circles.

- `lineage-sdk` 0002: with `ro.vendor.waydroid.square_icons`, an adaptive icon's two layers are saved
  without Android's mask. An icon with a shape of its own is set on white at 72%; one that is a
  square already stays. `device_waydroid_waydroid` 0008 is the build switch, on in `build.sh`.
- Build 19 for this phone (2 min 26 s; build 18 is kept in `waydroid-images-build18/`), and the generic
  image's second build.
- Waydroid Helper 3.7.3: its icon without the "Helper" text and the screwdriver, redrawn from Waydroid's
  own logo.

On the phone since 17:50, with the maintainer's OK: all 19 icons were written again as squares of 256
pixels or more, and look right when cut to Lomiri's shape. Lomiri may show the old ones until it
starts again. Build 18's images are in `/var/lib/waydroid/images-build18`; build 17's were deleted from the
phone after a comparison with the copy on the PC. The maintainer restarted the phone afterwards: Android,
the shared folder and the icons came back as they should.

### W3, first part, 2026-12-22: a generic arm64 image

`WAYDROID_PROFILE=generic tools/waydroid/build.sh build` makes `waydroid_arm64` images, with 32-bit apps, for
phones other than this one: `out/waydroid-images-generic-waydroid_arm64/` (33 minutes, log
`waydroid-23.2-generic-build1.log`). It has a tree of its own, `waydroid-23.2-generic/`, a copy-on-write
copy of stone's, which was not changed.

- `patches/generic/`: stone-droidian's image patches without its window code, which is made for phosh.
  Android 16 alone reaches only AIDL HALs on the host; these patches bring the HIDL lookup back,
  which older vendors need for graphics memory, and a fallback for 5.4 kernels.
- The window code, the Back gesture and Download are the same as in build 18: `hwcomposer.waydroid.so`
  and `libfuse_jni.so` are byte for byte those of this phone's image.
- No phone's hardware is built in: no camera, vibrator or hardware codecs, no Bluetooth or NFC. No GPS:
  the host's stays with Ubuntu Touch, and the bridge is only in this port.
- Checked in the finished files: no Google apps, no build computer's name, all of the above.

**Not started on any phone.** This phone cannot run it (no 32-bit ARM). Before it can be given to others:

- **`autoconfig` for Waydroid's overlay**, ported from the Droidian addon, for camera, vibrator and codecs
  (next section).
- **The older vendors' libraries.** On Droidian, an Android 11 vendor's GPU driver needed
  `andromeda-vndk-compat-30`, or Android did not start. Done since ("Android 11 vendors' libraries").
- **Phones whose allocator is AIDL only:** the image declares the HIDL allocator, and `libui` waits for a
  declared one forever. They need that entry removed by `autoconfig`.
- The host's side (`patches/waydroid/`, the shared folder's service) as addon files.
- A test on the Nothing Phone (1).

### W3, second part, 2026-12-22: the hardware is found at boot

`addons/android/autoconfig/waydroid-autoconfig`, from the Droidian addon's `andromeda-autoconfig`. The generic
image has no phone's hardware in it. At boot, before Waydroid starts, this looks at what the phone's
vendor offers and writes the few files Android needs into Waydroid's overlay (a folder whose files
appear in Android as if they were in the image).

| Hardware | What it does |
|---|---|
| Graphics memory | HIDL 4.x: nothing, the image expects it. AIDL: takes the HIDL entry out, for which Android would wait forever, and links the vendor's mapper. HIDL 2.0 and 3.0: declares what is there |
| Camera | declares a HIDL provider; Waydroid finds AIDL ones itself |
| Vibrator, IR | declares them, in the vendor's version |
| Video codecs | runs Qualcomm's Codec2 service from the vendor partition, with its own options and codec list |
| Location | only where the bridge to Ubuntu Touch's location service is installed |

- **It keeps out of the way.** Files that somebody else put into the overlay stay and win. It notes its
  own and removes only those. With an image that does not ask for it (such as this phone's), it removes
  its files and does nothing, so going back to such an image needs no cleaning up.
- **It waits for the vendor's services**, at most 60 s. If there is no graphics memory service by then,
  what the last start wrote stays.
- What it found, and why, is in `/var/lib/waydroid/autoconfig/report.txt`.
- `waydroid-autoconfig.service` runs it before `waydroid-container.service` (replaced since: "One image
  for this port too").
- The image's side: `patches/generic/device_waydroid_waydroid/0004`, a marker file and the HIDL
  allocator's entry in a file of its own, which the overlay can replace.

Checked:

- `addons/android/tests/test_autoconfig.py`, 10 tests with made-up phones: this one, an Android 11 one,
  the four kinds of allocator, late services, somebody else's files. For this phone the result is the same
  as the configuration made by hand that its own image has built in.
- On this phone, only looking (`--dry-run`), nothing written: all of the above found in 1.2 s.

- Both generic images built again with the marker (logs `waydroid-23.2-generic-build3-*.log`), the second
  one now also as `arm64_only` (`out/waydroid-images-generic-waydroid_arm64_only/`, since renamed `out/waydroid-images/`), which this phone can run.
  Unpacked and compared with the phone's own image: what is missing from the vendor side is what the tool
  writes, and nothing else. The other differences are the libraries rebuilt for HIDL lookups, a
  temporary `/metadata`, and `propwatch`, a small Andromeda program that nothing here uses. No Google apps,
  no build computer's name.

**Started on this phone at 18:24**, with the maintainer's OK: the generic `arm64_only` image, with the tool
in `/var/lib/waydroid/giuliac/` and its unit in `/etc/systemd/system`. Android was up in 14 s, without a crash:

| Hardware | Seen in Android |
|---|---|
| Graphics | the vendor's Adreno 750 driver, the host's AIDL allocator |
| Camera | 6 devices from the vendor's provider (listed, no picture taken yet) |
| Video codecs | 17 of Qualcomm's; a 2 s screen recording used `c2.qti.avc.encoder` |
| Vibrator, IR | both services found; a 150 ms vibration was accepted |
| Location | GPS from "Ubuntu Touch location service", through the bridge |
| Sensors, sound | 8 sensors through sensorfw; the audio service runs |

The shared folder is mounted, and Android's Calculator opens in its window. The maintainer then tested photo and video, sound, vibration and a restart of
the phone: all passed, and the tool ran by itself at boot.

To go back to build 19: stop Waydroid and its container service, put `images-build19` back as `images`
and its `waydroid.cfg.build19` back as `/var/lib/waydroid/waydroid.cfg`, then restart
`waydroid-autoconfig.service`, which removes its files.

#### The codec service's endless question, 2026-12-22

Qualcomm's Codec2 service loads `libqc2vppfilter.so`, a plug-in for video post-processing (such as making up
frames in between). It waits for the vendor's `vppservice`, which runs on the host and which Android in
Waydroid cannot see, so some of its threads asked `servicemanager` for it for as long as Android ran.

The plug-ins are listed in the vendor's `etc/media<variant>/video_system_specs.json`. `waydroid-autoconfig` now
writes a copy without that one line into the overlay. Letting Android reach the host's service was the
other way; nothing here asks for what it does, and decoding would then hang on one more host service.

| On this phone | Before | After |
|---|---|---|
| `servicemanager`, 10 s with no video playing | 6.2 to 8.7% of a core | 0.0% |
| Log lines about it in 10 s | about 360 | 0 |
| H.264, HEVC, VP9, AV1, 1080p, 300 frames each | all decoded | all decoded, same pictures |
| H.264 and HEVC encoders, 720p, 150 frames | all encoded | all encoded |

AV1 decoded more slowly on average without the plug-in, about 330 instead of 415 frames per second over ten
runs each, which vary from 268 to 547; the reason is not known. The other formats show no clear
difference. Installed on the phone at 18:44 and measured again after a restart of Android: the numbers
above, no crash, all hardware found as before. Tests: two more in `test_autoconfig.py`, 12 in all.

The phone's own image (build 19) has the same service and lists the same plug-in, and no tool to change
it, so it should have the same drain.

### One image for this port too, 2026-12-22

Decided by the maintainer: this port publishes the generic image, with `waydroid-autoconfig` in its system
image, and has no Android image of its own any more. Build 19 was the last.

- **`tools/waydroid/build.sh`** has no profiles. It builds `waydroid_arm64_only` into `out/waydroid-images/`,
  which `make-ota.sh` publishes; `WAYDROID_DEVICE=waydroid_arm64` builds the one with 32-bit apps for other
  phones into `out/waydroid-images-waydroid_arm64/`. The switches that build one phone's hardware in are
  still in the patches, and always off.
- **Waydroid runs the tool itself**, each time it starts Android and before it mounts the images
  (`patches/waydroid/0005`), so the boot unit is gone. The unit ran only at boot: after a first
  `waydroid init`, Android would have started without any of the files, and waited for graphics memory
  forever. It waits for the vendor's services for 20 s at most here, because the session that asks
  gives up after 25. A missing or failing tool does not stop Android.
- **`tools/build-rootfs.sh`** puts the tool in `/usr/libexec/`.
- **Nobody's phone can break by this:** no release has offered Android images yet. The first one that does
  (v0.1.0-alpha.4) must have this system image, not an older one. An older system image with the
  generic Android image would hang at Android's start.

**On the test phone**, until it gets a system image with this: the unit in `/etc/systemd/system` and the
tool in `/var/lib/waydroid/giuliac/`, as before. Afterwards, `sudo systemctl disable
waydroid-autoconfig.service` and remove both; left in place they do no harm.

Checked on the build computer, nothing on the phone:

- `build.sh` without profiles (log `waydroid-23.2-generic-build4.log`, about 2 minutes): file for file the
  image that is on the phone, but for the build date. `out/waydroid-images/` holds the phone's one, by
  its checksums. Build 19 is kept in `waydroid-images-build19/` on the build drive.
- The whole release system image, built in a scratch folder (5 minutes): the tool is in it, owned by root and
  executable, and so is the patched `container_manager.py`.
- That function, run with everything around it replaced: the tool runs before the images are mounted, and
  Android starts all the same if the tool is missing or fails. The tool's 12 tests pass.

**Not run on a phone yet:** Waydroid starting the tool itself. That comes with the next system image. The
patches have been built only in `waydroid-23.2-generic/`, not on a freshly synced tree.

### Android 11 vendors' libraries, 2026-12-22

The image is Android 16 and has the libraries that Android 14 promised to vendors' code (VNDK 34). The
Nothing Phone (1) has an Android 11 vendor (VNDK 30), and under Droidian needed two things more:
`libion` for its graphics driver, without which Android does not start, and all of VNDK 30 for
Qualcomm's video service. Now brought to Waydroid. Nothing was done on that phone.

- **`addons/android/vndk-compat/prepare.sh 30 OUT`** fetches AOSP's prebuilt VNDK 30 at a fixed commit, checks
  its 574 libraries against `30/files.sha256`, and lays them out with their licence texts (109 MB).
  They are not in this repository. They are the same files as in the Droidian package.
- **`waydroid-autoconfig`** looks for them in `/usr/lib/waydroid-autoconfig/vndk-compat/`, or
  `/var/lib/waydroid/autoconfig/vndk-compat/` for a try by hand. It copies into the overlay what that phone
  needs: `libion` for 32-bit and 64-bit programs, and the video service's side of the rest. On
  the Phone (1) that is 46 MB, once; later starts find them there (0.2 s). Without them it says so
  in its report. A vendor of Android 14 or later gets none.
- **`addons/android/tests/link-check.sh VENDOR OVERLAY`**, new: loads a phone's graphics driver and video
  service in the generic image on the build computer. It runs the image's own linkers (in qemu), with the
  linker's rules as they are on the Ace 5. It can show that something will not load on a phone nobody
  has here; it cannot show that the hardware then works.

Tried with the Phone (1)'s real vendor partition: Nothing OS 3.2, build 250701-1737, from the
[Nothing archive](https://github.com/spike0en/Spacewar_Archive), its hashes checked; the vendor build
2507011737 that the Ubuntu Touch port runs on. Halium's answers (its services) were made up from what was
recorded on that phone under Droidian.

| | Without the libraries | With them |
|---|---|---|
| 32-bit graphics driver | 1 of 7 files: "libion.so not found: needed by libgsl.so", the error seen on the phone | 7 of 7 |
| 64-bit graphics driver | 7 of 7 | 7 of 7 |
| Video service (32-bit) | does not link | links |
| Its own libraries | 0 of 13 | 13 of 13 |

- The Ace 5's vendor on the same bench loads whole, as it does on the phone. The tool's result there has
  not changed (looked at only).
- What the tool writes for the Phone (1) is what worked there under Droidian: the service, the
  hardware declarations and the codec lists.
- Loaded libraries of the video service crash the test program if it ends normally, in their
  clean-up. The service does not end that way, and ran on the phone; not looked into further.
- `test_autoconfig.py` has 14 tests now.

**Open for the test on the phone:** whether Android starts, and everything that needs the
hardware. Ubuntu Touch there has no location bridge (this port's is only in this port), so no GPS in Android.
The device files that Android's start reset under Droidian (Bluetooth, fingerprint, NFC) are to be
watched. The image to use is `out/waydroid-images-waydroid_arm64/`, with 32-bit apps.

### The installer, 2026-12-22

`ut-android-addon-0.1.0.tar.xz` (22 MB, 111 MB unpacked) brings Ubuntu Touch's side of the Android apps to a
phone that has none of it: the patched Waydroid, `waydroid-autoconfig` with the Android 11 libraries, the
shared folder and the location bridge. Made and tried on the build computer only; **it has not been on a
phone yet**.

- **`addons/android/build.sh VERSION`** makes it, in about 15 s, with the same bytes each time. It takes
  each Waydroid package of UBports listed in `package/waydroid.lock` (four, from September to December),
  checks its hash and applies `patches/waydroid/`.
- **On the phone** it lives in `/userdata/ut-android-addon`, with units in `/etc/systemd/system` and in the
  user's `~/.config/systemd/user`. The system partition is not written.
- **The hash gate.** At boot the whole `tools/` folder of the patched Waydroid is mounted over the
  system's, and only if the system's is, file for file, one the patches were made for. After an update
  with a new Waydroid the system's own stays: Android then works in one window, and a drop-in for Waydroid's
  unit still sets up the hardware.
- **No sysext**, against the proposal above: Android needs no new file in `/usr`.
- **`install.sh --check`** says what a phone would get and writes nothing. `addon status` says what is in
  use, `addon uninstall` takes it off.
- **What it refuses:** a system that has all this built in (such as this port's next image), a running
  Android, damaged files, units of the same name that are not its own.
- **Left out:** the page in System Settings (it needs a file in `/usr`), and the Android images, which have
  no public address yet.

`tools/waydroid/make-ota.sh` now writes the images' download index for both kinds of processor, and for
vendors of Android 11, 14, 15 and 16. For Android 12 to 13 there is no entry until their libraries are
there: `waydroid init` then stops with an error, instead of installing an Android that would not start.

**How it was checked.** `addons/android/tests/test_package.sh` runs the installer inside UBports' own root
filesystem for the Nothing Phone (1), emulated, in a throwaway Docker container, with that phone's real vendor
partition. 34 checks in five parts, all passed with the stable release (version 3) and with a daily one
(546): what is written and what is not, the owners of the files, updating while in use, uninstalling, an
unknown and a damaged Waydroid, the refusals, and Ubuntu Touch's own Waydroid code fetching the right images
from a local server.

Three faults it found, fixed:

- Uninstalling on a kernel without the shared folder left the addon's unit enabled: `systemctl disable`
  disables none of its units if one of them does not exist.
- An update that drops a part (such as `--no-location`) left that part's link behind.
- An update over an addon started by hand would have removed the folder still mounted over Waydroid's.

**What this cannot show:** systemd does not run there, so units were checked and enabled, not started.
Halium's answers are made up, and Android itself does not start. The order at boot, the hook before
Android's start, location, and everything that needs the hardware are for the test on the phone.

### On the Nothing Phone (1), 2026-12-23: the first installation

The Android addon's first time on a phone, and the generic image's first time on an older vendor (Android 11,
kernel 5.4), on an untouched 24.04-2.3 with the graphics addon. **Android 16 started at the first try.**

- `install.sh` 0.1.0 ran without a restart. The patched Waydroid was put over the known version (18 September).
- **The image came the way others will get it:** `make-ota.sh`'s channels served on the build computer, through the USB
  cable (`adb reverse`), with `sudo waydroid init -f -c ... -v ...`. Both images arrived bit for bit.
- Ready 49 s after the first tap, 20 s at the second start.
- `waydroid-autoconfig` found the HIDL allocator, the camera provider (HIDL 2.4), the vibrator (AIDL) and Qualcomm's video
  service, and brought VNDK 30's `libion` and libraries. The location bridge connected.
- **The maintainer's tests all passed:** picture and touch, a photo and a video, playing it with sound, vibration, rotation,
  and Ubuntu Touch's own camera afterwards.
- Of the device files that Droidian's Android had reset (Bluetooth, fingerprint, NFC), none changed. `/dev/video0` and
  `video1` went from `system` to `root`, with the same mode and group; both sides' cameras still work.
- No shared folder, as the kernel is older than 5.12.
- App windows were then switched on by hand (both settings, and Android's own rotation off, as the helper does).

**What a new user would meet, and should not.** The addon leaves plain Waydroid behind until somebody changes its settings:

1. All of Android is in one window, with a home screen of its own. App windows should be on from the first start.
2. LineageOS's setup assistant comes first. Droidian's addon ends it; there it even hid the first apps opened.
   Without it, the language has to come from Ubuntu Touch, or Android is in English.
3. **With app windows on, a fresh Android has no icon at all:** `patches/waydroid/0003` hides Android's own apps, and there
   are no others yet. Not noticed on the Ace 5, which had apps already.
4. The image needs a long command, and nothing opens Android once before its icons exist.

### Version 0.2.0, 2026-12-23: ready from the first start, and a vibration strength

Answers the list above, and a request of the maintainer: Android's vibrations are far too strong on the Nothing Phone
(1) and too weak on the Ace 5, while Ubuntu Touch's own are fine, so they need a strength of their own, set in
Waydroid Helper. Its first run on a phone is at the end of this section.

**Ready from the first start** (`patches/waydroid/0006`, `waydroid-autoconfig`, `install.sh`):

- *App windows* are on, as a first value in `waydroid.prop` that Android's own setting overrides later. **Only with a qtmir
  that has our fix 0003**, recognised by a line of its log in the library: with UBports' own, Lomiri ends when a window left
  by Back comes back for the second time. So the graphics addon (`--compositor`) comes first; without it Android stays in
  one window, and the installer says why.
- *Language and time zone* come from the user's session. Android's own rotation is off while there are app windows.
- *The setup assistant* is hidden by an overlayfs whiteout (a character device 0/0) in Waydroid's overlay. It normally marks
  Android as set up; the patched Waydroid does that instead, and the assistant is hidden only with such a Waydroid.
- *Icons:* Android's Settings and its browser are shown, as "Android Settings" and "Android Browser".
- *The image:* `install.sh --images ADDRESS` downloads it and starts Android once. `addon images ADDRESS` repeats that after a
  failed download. An installed image is left alone. The public address goes into `package/images-address`, empty so far.

**The vibration strength** (`addons/android/vibration/waydroid-vibrator-bridge.py`, a service in the user's session):

- Qualcomm's vibrator HAL never goes below half of the motor's drive, whatever Android asks for. So the bridge gives Android a
  vibrator of its own (`IVibrator/default` in Waydroid's service manager, which Android asks before the host's) and plays
  on the motor's input device. Without the bridge, or with another kind of motor, Android uses the HAL as before.
- 0 to 200 %, in `~/.config/ut-android-addon/vibration-strength`; a change is felt at once (see the end of this section for what comes). 100 %
  is what the app asks for. Above that the drive still ends at the vendor's limit; a tap at the limit gets longer (at
  most 2.5 times), and an effect at its limit becomes a stronger one or a plain push.
- **The Nothing Phone (1) starts at 50 %, with long vibrations at 8 % of the full drive:** both values were found right by the
  maintainer on Droidian. Between a tap (50 ms) and a long one (150 ms) it goes over gradually. The Ace 5 starts at 200 %, others at 100 %.
- *Two things the kernel sources showed, that would have gone wrong:* on the Ace 5, "stop" does nothing on this device; only
  erasing the effect stops the motor. And the Phone (1) calls itself `halium_arm64` in `ro.product.device`; with that name it
  would have started at full strength. The bridge reads the vendor's name, and waits until there is one.
- The Ace 5's system image gets it too (`giuliac-waydroid-vibrator.service`, `tools/build-rootfs.sh`).
- Waydroid Helper 3.8.0 has the slider under "Android options", shown only where the bridge runs. It also recognises phones with
  the addon now, and no longer offers them Waydroid's own images.

**Checks:** `test_package.sh`, now six parts, 57 checks on stable version 3 and on the daily build; `test_vibrator.py`, 26 tests
with a motor that behaves like the Ace 5's; `test_autoconfig.py`, 17 tests (one skipped: it needs the Android source tree); the
helper's page drawn with Lomiri's components and a simulated finger. Not covered by them: Android calling the bridge, how
any strength feels, and a first start without the assistant.

**On the Nothing Phone (1), the same day:** 0.2.0 went over 0.1.0, and Waydroid Helper 3.8.0 was installed for the first time.

- The bridge found the motor and all six of the vendor's effects, at 50 %. The maintainer: the slider works. They left it at 45 %.
- `waydroid-autoconfig` put the whiteout in place, Android got its locale and time zone (`en-US`, `America/New_York`), and Settings
  and the browser have their entries. **Not shown by this:** a first start, as this Android was set up already.
- Android 16 found the bridge in Waydroid's service manager and asked for its abilities. It also asked version 3's questions (transactions
  22 to 29), which got a plain error instead of "not supported". Android's source takes that as a failed query, asks once
  more, and uses the rest. Corrected in 0.2.1.
- That Android's own vibrations go through the bridge is not in this log, as 0.2.0 does not write them down. 0.2.1 notes each
  kind once after each start of Android.
- **The maintainer: at 45 % Android feels just right, but the slider's own vibration quite weak**, so finding a strength takes a few
  trips between the panel and an app. The sample was a guess, a CLICK effect and a long one at 8 % of the drive at 50 %. By
  Android's source its keyboard asks for that same CLICK, so what felt stronger is not known yet. 0.2.1 therefore **plays
  Android's last vibration again** at the new strength (a long one for 0.6 s at most), and logs each kind that Android asks for.
- The installer said "through the phone's own service", because it asked before the bridge had its motor. 0.2.1 waits up to 5 s.

**0.2.1 on the same phone, with Waydroid Helper 3.8.1: the slider now feels exactly as Android does** (the maintainer). They left it at 40 %.

- *What Android asked for:* the CLICK effect, and 2.6 ms later 20 ms at full strength, its replacement for an effect that reports a
  length of 0 ms. **That length was a mistake of the bridge, not the phone's.** The driver wants the size of the effect's data in
  bytes (6), the bridge gave the number of values (3, as in `linux/input.h`), and the driver then reports success and loads nothing. Found on
  the Ace 5, where all six effects had 0 ms as well. So up to 0.2.1 no effect of the vendor's was ever played: the first
  sample and Android's taps were whatever the motor had been set to last, and then the replacement. Corrected in 0.2.2, which
  also refuses effects without a length. **On this phone taps will feel different with 0.2.2**, so 50 % has to be tried again.
- *Waydroid Helper did not open after its update.* Lomiri had paused the old one in the background, and it never finished
  closing; Lomiri queued every new start behind it. `sudo click install` normally ends the app first, but had no connection to the
  user's session bus. The old one has to be closed before an update. 3.8.2 also ignores answers for a page that is closed.

**The Ace 5, the same day**, with the corrected bridge started from `/tmp` in place of an installed one, and Waydroid Helper 3.8.2:

- **First test: 20 % and 200 % felt the same.** Android had not been restarted (its `system_server` was from the evening before), so it
  still used the vendor's HAL; it looks for a vibrator only when it starts. The bridge now reports whether Android has asked it for
  anything, and Waydroid Helper 3.8.3 says "Not in use yet" with what to do.
- The slider's own samples were weak for another reason. The driver's effects are stand-ins here, all six the same with 3.6 V, and a plain push
  gets 1.26 V. **The vendor's HAL plays waveforms of its own**, from `libqtivibratoreffect.oplus.giuliac.so`: a click of 8.7 ms with up to
  7.7 V. Android asks for it at medium strength (5.8 V), Ubuntu Touch's keyboard at full.
- So the bridge now reads the waveforms from the vendor's library, as the HAL does, and scales their voltage. The Nothing Phone (1)'s
  library has two, for click and double click; its other effects are the driver's. Nothing of the vendor's is in this repository or in the
  package.
- At 133 % Android's click is what Ubuntu Touch's keyboard plays. Above that it becomes the vendor's heavy click, up to 7.7 V. The vendor has
  no stronger tap, so that is the end of the scale.
- **Second test, after a restart of Android: it works, and 200 % feels just right** (the maintainer). Android asked for the click at medium
  strength, and the driver's log has 18 heavy clicks at full strength. 200 % is therefore this phone's starting value. It is also the
  end of the scale. Only the click was asked for: long presses and longer vibrations were not in this test.
- Installed for good until a system image has it: the bridge in `/var/lib/waydroid/giuliac/`, started by
  `~/.config/systemd/user/giuliac-waydroid-vibrator-early.service`, which does nothing once `/usr/libexec/giuliac/` has the bridge. With
  Waydroid Helper 3.8.3. After a restart of the phone Android's taps are still strong (the maintainer).

**0.2.2 on the Nothing Phone (1), the same day: Android's taps weak at any strength.** A step back from 0.2.1, caused by the corrections above:

- This phone's driver has none of the vendor's effects, and its library only Qualcomm's sample, one sine wave of 6 ms for click and double
  click. 0.2.1 loaded nothing, so Android played its replacement of 20 ms, which had felt right at 45 %. 0.2.2 played the sample instead.
- Above 135 % a push was to take over, but it kept the sample's 6 ms, so it was as weak.
- **0.2.3:** a phone that has no HEAVY_CLICK has no effects made for it. The bridge then plays every effect as a push: 20 ms for a click, as Android's
  replacement, 10 for a tick, 30 for a heavy click. Checked with a made-up motor: 45 % is the push that was right, and each step
  up to 200 % is stronger. **On the phone since 13:02: the strength is back** (the maintainer), at 45 %. Only a click was asked for, and
  the slider was not moved with it. Nothing changes for the Ace 5, which has all six effects.

**The first start of a fresh Android, 0.2.3 on the Nothing Phone (1), the same day: all tests passed** (the maintainer).

- `tools/phone-debug/waydroid-first-start.sh begin` set the phone's Android data and app entries aside by renaming them, and started Android as
  the installer does. `back` returned them afterwards, and the old Android started with its own entries. It needs no root.
- Ready 34 s after the start, without anything opened by hand. Android Settings and Android Browser were in the app list with their icons, everything
  else of Android's hidden, "Waydroid" too.
- App windows on, time zone `America/New_York`, no setup assistant. The locale was `en-US` as well, which says nothing, as it is Android's own default.
- The maintainer's tests: both apps open in windows of their own, switching, Back twice, rotation, keyboard, vibration, the time.
- Lomiri ran through all of it, and no service of the addon restarted.
- Not part of it: the image download by `install.sh --images` (checked in a container, and by hand with 0.1.0), and another language.

With this, everything on the list of what a new user would meet has been answered. **What is left before others can use the addon** is a public address for
the image, and the release itself.

### The images' release, prepared 2026-12-23

`out/waydroid-release/` (not in the repository) has everything for a GitHub release `waydroid-20261222`: the four archives of `make-ota.sh`, the
index files for `waydroid/ota/`, the text, the steps for the maintainer (`PUBLISH.md`) and a check from outside (`check.sh`). Nothing was sent.

- Both architectures share one address, which is also the one in `INSTALL.md` and Waydroid Helper. The arm64 archives are byte for byte those
  tested here with `waydroid init`.
- `sources-waydroid-20261222.xml` names all 1183 source projects. For the 48 with patches it has the public version below them.
- Looked for in the unpacked system partitions, and not found: the build computer's paths and name, Google's apps, Widevine, ARM translators.
- **Open: the signing keys.** The images are signed with AOSP's public test keys (`framework-res.apk`: `27:19:6E:38...`), so an app that somebody
  signs with them gets the rights of a system app. LineageOS's build takes own keys from `vendor/lineage-priv/keys`. A later change is likely to cost
  users their Android data, as Android refuses system apps whose signature differs from the one in its data. To be decided before the first release.
  Decided and done the same day, see the next section.
- `NOTICE.md` now names `patches/waydroid/0006`.

### The images' own keys, 2026-12-23

The maintainer decided for own keys before the first release. The release is now `waydroid-20261223`, and the files of the day before are gone.

- **`tools/waydroid/make-keys.sh FOLDER`** makes 56 keys (RSA, 4096 bits, no password, as the build signs without asking): 8 general ones, 35 for
  Android's own modules (APEX), 1 shared by the two modules of the vendor partition, 11 for apps inside modules, and `testkey` as a copy of
  `releasekey`. It never replaces a key and refuses a folder inside a git repository. The maintainer's are in `~/.android-certs/waydroid`.
- **`tools/waydroid/build.sh`** copies them into the tree for the build only and removes them afterwards (`WAYDROID_KEYS` names another folder).
  Without keys it warns and signs with the public ones.
- **`tools/waydroid/check-keys.py`** then looks at each app and module, at the apps inside modules and at the modules' inner seals, and stops the
  build if one isn't signed with our keys or if a private key is in a file. It turns the old images down (206 findings in the system
  partition) and finds planted keys. It also found the two vendor modules, which the first list had missed.
- Its first version reported private keys in nearly every app. That was the check: it looked for a piece of the key's public half, which is part of
  every signature. It now looks for a piece of the private exponent.
- Both images, 176 signed files each: all ours. The one exception is `com.android.apex.cts.shim` with its two apps, an empty module that
  Android accepts only as Google built it.
- Compared with the images before, file by file: the same files; other signatures; `build.prop` with other dates and `release-keys`; and
  the certificate lists (`otacerts.zip`, `*_mac_permissions.xml`). Nothing else differs, and the 1183 source versions are the same.
- **Android data from before should survive, from reading the source** (tried below). Android reads all signatures again when it sees an update, and it
  recognises one by `ro.build.version.incremental`, which each build changes (the fingerprint stays the same). For apps of the system it then
  takes the new signature and keeps the data (`ReconcilePackageUtils`).
- **On the Nothing Phone (1) since 14:06 the same day, over the Android it had.** `tools/phone-debug/waydroid-new-images.sh` copies Android's
  data, sets the old images aside and starts the new ones; `back` undoes it. It was tried in a container first.
- Ready 29 s after the start, at the first try, without a restart of Android's system process. Android's own record
  (`data/system/uiderrors.txt`) names 135 system packages, each once, with "signature changed; retaining data", and no mismatch. Among them are
  `networkstack` and `networkstack.tethering`, which share an identity, the second one inside a module.
- App windows, time zone and language are still set; the vibration and location services connected by themselves.
- After a restart of the phone all of the maintainer's tests passed: windows, Back, rotation, keyboard, vibration, sound, camera. The log agrees:
  Android ready in 22 s, one start of its system process, no service restarted, paused while its windows were closed and running again
  when one opened.
- The phone came up without adb (the debugging connection) after that restart, with USB storage only, until the maintainer reconnected it. The
  cause was not found. Which mode USB comes up in is up to Ubuntu Touch's `usb-moded`, which was not changed.
- Not shown there: apps the user installed, as that phone has none.
- **On the Ace 5 since 14:31, the arm64_only image, in the same way.** Ready 17 s after the start. Android wrote "Upgrading from ... (1797980954) to ...
  (1798052153)", then 136 times "signature changed; retaining data", and no mismatch. The 7 apps the maintainer had installed are all there, with
  the same installation files, the same user numbers and as many data files as before. The maintainer's tests passed. The log up to
  15:26 has no crash of an app, one start of Android's system process, no service restarted, and Android paused from 14:33 to 15:10 while unused.
  The phone itself had not been restarted by then (up since 12:40).
- **Restarted at 16:04, all of the maintainer's tests passed again.** Android ready in 13 s, one start of its system process, no crash, vibration and
  location connected by themselves, the shared folder in place, the 7 apps there. With this both images have passed on a phone each.
- The images before are kept in `out/waydroid-images-old-test-keys/`.

### Both addons in repositories of their own, 2026-12-23

At the maintainer's request both addons are released: [ut-graphics-addon](https://github.com/alpha-liu-01/ut-graphics-addon) 0.3.3 and
[ut-android-addon](https://github.com/alpha-liu-01/ut-android-addon) 0.2.4. Further work on them belongs there. `addons/` here is what
they were made from.

- **They stand alone.** The Android one also got `patches/waydroid/`, `waydroid-share` and `waydroid-gnss-bridge.py`, which this port's image uses
  as well: a change to one of these has to be made in both places. The Android image's build stays here.
- **Licence:** MIT for the maintainer's own files. `compositor`, `refresh-rate` and the build steps came through stone-ut, which is GPL-3.0, but only the
  maintainer wrote them, so they are MIT as well. Patches keep the licence of the project they change: GPL and LGPL for Mir, Lomiri, qtmir
  and Waydroid. `compositor/sources.sh` packs the source of the GPL and LGPL libraries, which the release has beside the archive.
- **Built from the new repositories alone, with empty build folders.** Graphics: every program and library is the same, byte for byte, as in 0.3.2; only texts
  differ. Android: against 0.2.3, only texts, comments and the image's address differ.
- **Tests, on stable version 3 and daily:** graphics 109 checks on each, Android 58 on each, and the Android ones for vibration (26) and hardware (17, 1 skipped).
  0.3.3 and 0.2.4 themselves have not been on a phone.
  Corrected on 2026-12-24: the graphics addon that ran on the Nothing Phone (1) is 0.3.1, not 0.3.2 as the release text said until that day. Compared on the phone, all of its
  programs and libraries are the same in 0.3.3; only texts differ.
- The Android addon has the address of the images' release built in. It was marked as a pre-release until that release was public (next section).

### The Android images are public, 2026-12-24

Published at the maintainer's request, after they made a backup of the signing keys:
[waydroid-20261223](https://github.com/alpha-liu-01/giuliac-ut/releases/tag/waydroid-20261223), tag on `2e79bbd`, marked as a pre-release. The index files,
which are what phones read, are in `waydroid/ota/` of this repository (`ae84f91`).

- **The upload.** All six files at once ended in a timeout on the home network (HTTP 408, slow upload). Over a phone's hotspot, one at a time, the two
  system archives went through on the first try, in 48 and 39 minutes. GitHub cannot resume an upload.
- **Checked:** GitHub's SHA-256 of all six files against the local ones, before publishing; each index file from outside, with its archive's size
  (`check.sh`), and its checksum against `SHA256SUMS`. All as they should be.
- ut-android-addon 0.2.4 is no longer marked as a pre-release, and the note about the missing image is gone from its text.

**A phone got them from there the same evening:** the Nothing Phone (1), with the public 0.2.4 archive and `install.sh --images ADDRESS`, over 0.2.3 and
existing Android data.

- The download took two and a half minutes at about 10 MB/s. Both images have the published checksums. Waydroid's update addresses changed from the test server to the
  public one, and its other settings stayed. Android was ready 20 s after its start.
- After a restart of the phone all of the maintainer's tests passed. So 0.2.4 has run on a phone now.

**Found in that test: Android's media service can crash on a video's still picture.** `mediaserver` (32-bit) ended once with a null pointer, 69 s after its start. Android
starts it again by itself, and the maintainer noticed nothing.

- The place, from the build's own symbols (same build ID): `FrameDecoder::handleOutputBufferAsync()`, `FrameDecoder.cpp:818`, `converter.wrap()->data()`.
  `wrap()` gives nothing if the decoder's picture cannot be used where it lies, for example with too much space between its brightness and colour parts.
  The two other callers of `wrap()` check for that; this one does not. It is the way thumbnails are made since Android 16's `thumbnail_block_model`.
- A mistake in Android itself: `main` and `android16-qpr2-release` have the same line on 2026-12-24. The source is the same as in the images before the signing keys.
- Not known: which video it was, and which decoder. Expected from the code: that thumbnail is missing, and whatever else the service was playing stops.
- **The fix, 2026-12-25:** `tools/waydroid/patches/generic/frameworks_av/0001`. If `wrap()` gives nothing, the whole stored picture is copied, as the converter's other two
  users do.
- **The crash, repeated on purpose with the published image** (Nothing Phone (1), 2026-12-25): `tools/phone-debug/still-test/` makes 27 short test pattern videos and asks
  Android for a still picture of each, as a gallery does. **17 of the 27 end `mediaserver`**, all at the same place as above: H.264, HEVC, VP9 and MPEG-2, among them 720p, 1080p
  (lying and upright) and 4K. So on this phone most videos have no thumbnail, and each try interrupts whatever the media service plays. The maintainer's tests had not shown it.
- **Why some work:** 640x480, 854x480 and 1024x1024 are fine. The phone's decoders round the height up to a multiple of 512 lines, and the colour part
  comes after that; Android allows for 64. Calculated with 512, this gives the right answer for all nine sizes checked; with 32, for three.
- Six videos had no picture and no crash: AV1, VP8, H.263 and MPEG-4. The phone's own list has no decoder for them. A gap of its own, open.
- The four pictures that came are complete. `compare.sh` finds small colour differences in two, as the test videos do not name their colour standard.
- **First try on the phone:** no crash with any of the 27, and 21 pictures instead of 4; the log has "copied the output, as it cannot be wrapped" 17 times. 20 pictures were right. The
  video whose visible part starts 32 lines and columns inside the stored picture showed the hidden edge: the first version of the patch copied from the wrong corner. It
  now copies all of the stored picture and leaves the visible area as the decoder reports it.

**Found in the same test: Android sometimes does not start.** The first start after the swap was not ready after three minutes, and systemd ended it. The next one, with the same
images, was ready in 25 s.

- Android's own reports from the hang (`data/anr/`): the system waited for SurfaceFlinger, and that for `IWaydroidDisplay`. The composer service, which offers it, was up and connected
  to Lomiri, but the thread that registers it (`hwc_binder_thread`) was gone: it ends for good if the registration fails.
- **The cause:** Waydroid's libhidl patch "Always re-new ServiceManager" (`generic/system_libhidl/0004`). Each call sets a shared pointer to nothing and makes a new one under a lock,
  but returned it after the lock was released. The composer registers two services from two threads at the same time, so one can get nothing. A model of just this
  locking gives nothing in 2.5 % of the calls of two busy threads, and never if it returns under the lock. The message of the failed registration was not recorded.
- So it is a matter of chance, and the published images have it too. The fix is `generic/system_libhidl/0009`.
- `tools/phone-debug/android-start-log.sh` records a start; `android-starts.sh` starts Android several times in a row and says how long each took.
- **Images with both fixes**, now in `out/waydroid-images/` (arm64_only, build 1798178308) and `out/waydroid-images-waydroid_arm64/` (1798178157), logs
  `waydroid-23.2-framedecoder3-*.log`. All signed with our keys. Against the published images, these differ: `libstagefright.so`, `libhidlbase.so`, the five APEX modules with a
  copy of the latter (Bluetooth, media, media codecs, neural networks, NFC) and the `build.prop` files.
- `waydroid-new-images.sh next FOLDER` puts other images into a running test and keeps Android's data and the way back.
- **On the Nothing Phone (1), 2026-12-25:** no crash, and all 21 pictures match their videos, the one with the hidden edge too (SSIM of the brightness 0.980 to 1.000). The other 20 are
  the same, byte for byte, as with the first version of the patch. The first start after the swap took 24 s, and `android-starts.sh` ten more 19 to 21 s each: 11 starts, none
  stuck. Before, one of nine was. With that rate, 11 good ones in a row happen by luck about one time in four, so this supports the fix and does not prove it.
- The maintainer's own tests passed there too, with a restart of the phone. Android wrote no report of a crash or a hang from the swap on (`data/anr/`, `data/tombstones/`).
- **On the Ace 5, 2026-12-25:** the published image does not have the thumbnail crash there: 22 right pictures, no crash, and no picture had to be copied. The new image gives the
  same 22, byte for byte. Swapped over the existing Android data, all apps there; ten starts in a row, none stuck. Its old hang reports, of 2026-12-10, are other faults
  (NFC in an early build).
- Five videos have no picture there: VP8, MPEG-4, H.263 and MPEG-2. The image has ffmpeg's decoders for them and picks these, but no picture comes within 2 s. The Phone (1) has no
  picture of the first three either, without the wait. Whether such videos play was not tried. Open.
- The maintainer's own tests passed on the Ace 5 too, with a restart; Android ready in 13 s, no report of a crash or a hang.

### A release with both fixes, prepared 2026-12-25

`out/waydroid-release/` has everything for `waydroid-20261225`, from the very images that ran on the two phones: the archives, the index files, the source list, the texts and the steps
(`PUBLISH.md`). Checked: each archive's content against the tested image, each index file's checksum, size and address, a later date than the published ones, and the
version of all 1183 source projects against the tree (48 have patches, as before). The images and files of 2026-12-23 are now in `out/waydroid-images-20261223*/` and
`out/waydroid-release-20261223/`.

**Published the same day**, at the maintainer's request: [waydroid-20261225](https://github.com/alpha-liu-01/giuliac-ut/releases/tag/waydroid-20261225), tag on `5155e8e`,
marked as a pre-release, with its index files in `6c2204b`.

- **The upload** took three and a half hours at night on the home network, one file at a time, at 0.1 to 0.25 MB/s. The largest file ended in a timeout after 43 minutes
  (HTTP 408) and went through on the second try, in 73 minutes.
- **Checked:** GitHub's SHA-256 of all six files against the local ones, before publishing; from outside, each file's size and each index file (`check.sh`).
- The text of `waydroid-20261223` now begins with a line that says it is replaced, and why. Its files stay.
- **The update from the public address, on the Ace 5 the same morning.** The first `sudo waydroid upgrade` failed: `waydroid.cfg` there still had the address of the
  development server of 2026-12-10 (`http://10.15.19.13:8765`). Only this phone was affected; `INSTALL.md` and the Android addon use the public address.
- With `system_ota` and `vendor_ota` set to the public address (the old file is kept as `waydroid.cfg.before-20261225`), it went through in 2 min 19 s, about 8 MB/s. Both images have the
  tested checksums, and Waydroid's settings have the new dates. The phone had the same images before, put there by hand, so this tested the way they arrive and not
  a change of version. Android's first start after it took 13 s (next points).
- **Found there: after a failed update Android could not be started again.** Start in Waydroid Helper did nothing. `waydroid upgrade` stops Android, keeps its session program, and starts Android
  again at its end; without a connection, or when interrupted, it ended before that. The session program then waited for an Android that never came back, and since its service
  (`waydroid-session.service`) still ran, starting it again did nothing. A restart of the phone also clears it. Every phone with the Android addon up to 0.2.4 has this.
- **The fix**, in two places. `patches/waydroid/0007`: Android starts again however the update ends; if it cannot, the session ends, so that it can be started
  anew. Waydroid Helper 3.8.4: Start restarts a session that has no Android, and says so if an update is running. In the addon the patch is version 0.2.5.
  Checked on the build computer: `tests/test_upgrade.py` of the addon (the published file fails its tests of no connection, an interruption and a failed start), and the installer's 58 checks on
  stable and daily.
- **On the Ace 5, 09:35:** both installed while the phone was still in that state. One press on Start restarted the session, and Android was ready 13 s later, with the published
  images; no report of a crash or a hang, and the maintainer noticed nothing wrong.
- **A failing update on purpose, 09:41,** with a proxy that does not exist for this one command (`sudo env https_proxy=http://127.0.0.1:9 waydroid upgrade`): Android stopped, the
  download failed with the same error as in the morning, and Android was ready again 12 s later by itself, in the same session. Images and settings unchanged, vibration and location
  connected again, no crash report. A first try with `unshare -n` tested nothing: without the phone's network namespace `lxc-info` does not see the running container, so Android was
  never stopped. An interrupted update was tried only on the build computer.
- **Published at the maintainer's request:** [ut-android-addon 0.2.5](https://github.com/alpha-liu-01/ut-android-addon/releases/tag/v0.2.5), tag on `377f6c3`, now the latest release. The archive,
  downloaded again from outside, has the right checksums. The fix is its only program change since 0.2.4. The package itself has not been installed on a phone yet.
- **The Nothing Phone (1), 10:01:** `sudo waydroid upgrade` from the public address, with addon 0.2.4 and Android stopped. Both images have the published checksums, the settings have the
  new dates, Android was ready 24 s after its start at 10:10, and the maintainer's tests passed. It had the same images before, too.
- Addon 0.2.5 was not installed there at the first try: its installer refuses while Android is running (`waydroid session stop` first), and the instructions for the test did not say so.
- **Addon 0.2.5 on the Nothing Phone (1), 10:23,** over 0.2.4 with Android stopped, from the public archive, then a restart. Android was ready 25 s after its first start. An update made to
  fail as on the Ace 5 stopped Android at 10:29:59, and it was ready again by itself at 10:30:26. Vibration and location connected again, no report of a crash or a hang since 10:00, and the
  maintainer noticed nothing wrong. So the public package has run on a phone now.
- Seen in Android's reports there: its app compiler (`dex2oat64`) gave up twice at 02:08, before the update, on code that one of the maintainer's apps patches by itself. No system
  service was involved.

## G1, 2026-12-22: the graphics addon's drivers

The maintainer parked the test of the Android addon on the Nothing Phone (1), which runs Droidian now, and
chose the graphics addon as the next step. Its first layer, the drivers, is built and packaged:
`ut-graphics-addon-0.1.0.tar.xz` (5.9 MB, 36 MB unpacked). It was made
on the build computer first, then tried on the Ace 5 the same evening (below).

- **`addons/graphics/mesa/build.sh`**: Mesa 26.3.1 with Turnip and Zink, from a pinned commit, with UTDeck's
  18 patches unchanged. Built twice, the files are the same to the byte (47 s once the container
  exists). Against UTDeck's build of the same source, which runs on the Ace 5, all four libraries have the
  same size; the differences found are the compiler's patch release, build paths and Mesa's version label.
- **`gpu-run PROGRAM`** starts one program on these drivers, through the Khronos Vulkan loader in the
  addon's folder. Everything else on the phone stays on the vendor's driver.
- **`gpu-check`** says what works: the GPU, Vulkan, an OpenGL 4.6 picture drawn and read back, and
  whether Lomiri takes pictures from the GPU. `--x11` also looks for DRI3 in the X server.
- **`install.sh`** puts it into `/userdata/ut-graphics-addon`, with two links in `~/.local/bin`. It refuses a
  phone without an Adreno 6xx or later, and warns on kernels before 5.4.

**No boot unit and no sysext**, unlike the plan (A2). Nothing of this layer has to be in `/usr` or run
before Lomiri, so there is nothing that could stop a phone from starting. The boot unit, the hash gate and
the boot guard came with layer 2 (next section).

**Checked on the build computer:** `addons/graphics/tests/test_package.sh`, 17 checks, passed inside UBports'
stable (version 3) and daily (546) root filesystems for the Nothing Phone (1), emulated. The drivers load there
with that system's own libraries. `gpu-check` itself was tried on this computer's graphics cards, where it
drew the right picture.

**On the Ace 5** (20:10 to 20:16, with the maintainer's OK), from the unpacked archive in `/tmp`, in memory
only, so the installer itself has not run on a phone. Ubuntu's own test programs were used (`vulkan-tools`,
`mesa-utils`), with a screenshot of each window.

| Program | Path | Result |
| --- | --- | --- |
| `gpu-check --x11` | none (no window) | all OK in 1.1 s: Turnip on the Adreno 750, Vulkan 1.4.363, OpenGL 4.6 |
| `vulkaninfo` without `gpu-run` | the phone's own | still Qualcomm's driver |
| `vkcube-wayland`, `eglgears_wayland`, `es2gears_wayland` | Wayland, straight into Lomiri's buffers | right pictures; `es2gears` 83 fps |
| `vkcube`, `glxgears` | X11 with this port's DRI3 | right pictures; `glxgears` 118 fps |
| the same with `--x11-copy` | X11 by copies | right pictures; `glxgears` 109 fps |
| `vkcube`, `glxgears`, `eglgears_x11` with `--x11-copy` | an X server without DRI3 | right pictures, after a fix |

- **X11 without DRI3, as on other phones,** was imitated with a second `Xwayland -shm` in a window. Vulkan
  worked with `--x11-copy`; OpenGL refused to start ("DRI3 not available"). `--x11-copy` now also sets
  Mesa's `LIBGL_KOPPER_DRI2`, and OpenGL works. This is not yet the unchanged Xwayland of another phone. It has
  no vsync: `glxgears` ran at 380 fps in a small window.
- **OpenGL on Wayland with vsync stays at 83 fps** on the 120 Hz screen, where X11 gets 118. UTDeck found the
  same (85 fps) and why (its stage 6.3, F12): Mesa waits for Lomiri's answer to each frame, and Lomiri
  answers late. Its patch for two frames at a time ran past the screen's rate, so it was dropped, as the
  maintainer wanted vsync kept. `vblank_mode=0 gpu-run PROGRAM` turns the wait off for one program.
- Lomiri kept its process throughout, the kernel log has no GPU fault, and nothing was left on the phone.

G1's *done when* is met on the first phone. Open: the second phone, a kernel before 5.4, and `install.sh`
on a phone.

**The GPU governor setting** (`mod_percent`) is not in this layer; it came with the compositor part, below.

**Licence, decided 2026-12-22:** seven of the patches (`0003`, `0004`, `0006`, `0010`, `0014` to `0016`) were so far
only in UTDeck. The maintainer releases them under MIT, as Mesa is, and as the other UTDeck and dolphin-ut patches
already are in droidian-graphics-addon. This is about these patches, not about UTDeck as a whole.

## A2 and G3, 2026-12-22: display libraries with fixes, and the way back

The compositor part of the graphics addon, for UBports' **24.04-2.x stable, version 3**. In the package it is an
option, `install.sh --compositor`, as planned: layer 2 is the last to become a default. It was made
on the build computer first, then its files were tried on the Ace 5 the same evening (below). The daily release of the same week (546) has the same files.

**What had to be rebuilt: only qtmir.** Of the six files the fixes replace, five are the builds our patches
were made for. qtmir had one new commit (pressed keys are told apart by scan code); all patches apply.

| Component | Fixes | Built |
| --- | --- | --- |
| `mir-android2-platform` (`72f96d2`) | present-fence wait, live refresh rate (2), capture memory | the same file as stone-ut's |
| `mir1` (`5e637d`) | log line per frame, X11 window state, capture memory | the same file as stone-ut's |
| `qtmir` (`59ab05`), server library | minimize abort, first fullscreen state | the same file as stone-ut's |
| `qtmir`, QML plugin | textures Mir owns (2) | **new**, from the new commit |
| `qtubuntu` (`b4f0209`), Qt 5 and Qt 6 | the screen's real rate reaches apps | stone-ut's but for the compiler's version and the build ID |

The set of patches is stone-ut's: this port's without the X11 parts, which are layer 3. So five of the six files
have been in daily use on stone (Adreno 619, 120 Hz), on Ubuntu Touch 24.04-2.x.

- **`compositor/release.sh NAME ROOTFS`** reads which packages a release has, and their commits, into
  `compositor/releases/`. **`compositor/build.sh`** builds each component from that commit. A new release
  is these two commands, unless a patch no longer applies. **`compositor/compare.sh`** checks the result
  against the release: nothing exported or needed may be missing. Our plugin adds three symbols and
  one library, as stone's does.
- **`bin/compositor start`**, by a boot unit before the display starts, mounts the copies over the system's
  files. Each is used only over the exact file it was made from, and a component's files together or not at
  all.
- **The way back.** A second unit waits until Lomiri says that the phone was unlocked: then somebody saw the
  screen. Two boots in a row that end without that switch the part off, from the third boot on, until `compositor
  on` or a new version. A shutdown in order does not count. A process that merely runs was not taken as a
  sign, because a compositor can hang with a black screen.
- **GPU governor:** `mod_percent` 200, on Adreno 6xx only. stone-ut measured it under Lomiri on the 619: 57 to
  96-100 fps while scrolling. The 750 does not need it
  ([stage3-display-performance.md](stage3-display-performance.md)). (The first text of G1 above said that it
  had only been measured under phosh. That was wrong.)

**Checked on the build computer,** with `tests/test_compositor.sh` in UBports' stable and daily root
filesystems: 36 checks, all passed on both. Boots are played there. They cover the right files in the right
place, every symbol of the six files found in that system's libraries, failed boots and the way back, a
library that is newer, missing or damaged, updates and removal while in use.

**On the Ace 5** (20:39 to 20:57, with the maintainer's OK): the six files, over this port's own until the next
reboot, with everything in memory. The addon's own program put them there, with a gate made for this
phone's files, as the real one refuses here. One restart of the display.

- Lomiri and the system compositor loaded the addon's files; Lomiri was up and stable 21 s after the restart.
  The one new message is from this port's `Shell.qml`: qtmir has no `shellOrientationAngle` without the X11
  patches.
- The maintainer unlocked the phone and tried scrolling, apps, the keyboard, rotation, the screen off and on, and
  the refresh rate slider: all as before. The addon noticed the unlock.
- **Captures:** 40 sessions, and the compositor's EGLImage memory was the same to the byte (56.9 MB).
- **Textures:** `tools/phone-debug/subsurface-churn.py`, new, does what Wine's windows do: 2835 pictures of
  changing size in 114 inner windows, while 16 GPU windows opened and closed. No crash, Lomiri's image
  memory unchanged, no warning from Mir or qtmir, no GPU fault.
- **A window that minimizes itself** (`tools/phone-debug/x11-iconify-test.py`): the maintainer brought it back from
  the app switcher four times. Lomiri kept its process; with the packaged qtmir it aborts at the second
  return.
- **Frame rates** as with this port's own files: `es2gears` 84 to 88 fps on Wayland, `glxgears` 117 to 119 on X11.
- **Found and fixed:** the program that waits for the unlock asked every 5 s and used 8.6 s of processor time in
  about ten minutes. It now asks once a minute after the first two.

**Still not shown:** a real boot with the unit, and an untouched 24.04-2.x with the real gate. That needs
another phone: this port's own image has its own copies of these files.

The refresh rate slider (G2) and X11 on the GPU (G4) followed the same evening, below.

## G2, 2026-12-22: the refresh rate slider

System Settings > Brightness gets this port's slider on other phones too. It is in
`ut-graphics-addon-0.2.0.tar.xz` (7.2 MB), as part of `install.sh --compositor`, because Lomiri and the apps
follow a new rate only with the display fixes. **Checked on the build computer, then its service on the Ace 5.**

**One service for both kinds of phone** (`package/refresh-rate`). Qualcomm's display program (the composer)
takes the rate through one of two interfaces: HIDL on older phones (stone, the Phone (1)), AIDL on newer ones
(the Ace 5). The service tries each until one gives a sensible answer, up to about two minutes after the
start. Each try is a program of its own, as a wrong one could hang.

- **Found on the way:** Ubuntu Touch leaves libgbinder, the library for these calls, set for Android 9. stone-ut had
  measured that nothing is found that way on Android 14. This port's image sets it to Android 16; other phones' images
  do not. So the service itself goes through libgbinder's settings for Android 11 to 16.
- **Only rates at the resolution in use** are offered, so that the slider never changes the resolution, and none below
  48 Hz. Some panels list 1 or 10 Hz for still pictures; chosen by hand, the phone could hardly be used.
- **If the composer ends**, the service ends too and systemd starts it again, which also sets the kept rate again.
- **D-Bus name:** `io.github.alphaliu01.utgraphics.Display1`, with the same calls as `io.giuliac.Display1`. This
  port's own service stays, and so does its `DisplayTiming1` for UTDeck, which is not in the addon.
- **The bus rules.** The system bus reads who may take a name from two folders that cannot be written to on a phone.
  While the service runs, a copy of `/etc/dbus-1/system.d` with one more file is shown in its place, read-only as well.
- **The page** is one more gated file: UBports' `PageComponent.qml` (`af0dc4`) with 8 more lines. On another
  version of the page, or if Mir's platform library is not the addon's, there is no slider and no service.
- **The way back:** if two boots fail, the kept rate is dropped with the rest, as it may have been the reason.

**Checked** with `tests/test_rate.sh`, 38 checks, passed in UBports' stable and daily root filesystems. The D-Bus
daemon, Python, Qt and the page are that system's own; only the composer is played
(`tests/fake_gbinder.py`). The page is drawn on a screen in memory, and a mouse drags the slider. Among the cases:
both interfaces, a composer that hangs, ends or does not follow, two resolutions, a phone without the
service (no slider), and failed boots. The 53 older checks pass too.

**On the Ace 5** (21:56 to 21:58, with the maintainer's OK): the service only, from `/tmp`, as a temporary systemd unit
beside this port's own service. Lomiri was not restarted.

| Asked for | The panel, measured on its vsync timestamps |
| --- | --- |
| before | 120.17 Hz |
| 60 | 60.08 Hz |
| 90 | 90.12 Hz |
| 120 | 120.18 Hz |
| 75 | refused, still 120.17 Hz |

- **The interface was found by itself**, with libgbinder's settings for Android 15; those for 16 work too, those for 11 to
  14 do not. With Ubuntu Touch's own `gbinder.conf` (shown to the test program alone), the system's setting finds
  nothing, and the one for Android 16 still works. So the finding above holds, and the service gets around it.
- A normal user could read and set the rate, and each change was announced on the bus. This port's own service
  read the same rate every time.
- A change on a still screen took effect too.
- After a restart of the service the kept 60 Hz came back by itself.
- The bus took the added rules while Lomiri was running, and after the service stopped its folder was as before. The
  service used 20 MB of memory and no measurable processor time.
- At the end: 120 Hz, this port's saved rate unchanged, Lomiri the same process, all files removed.

**Still not shown:** the older interface (HIDL) through this service on a phone; the slider and the boot unit on a phone.
This port's Brightness page is its own, so the addon leaves it alone on the Ace 5. That needs a phone with an
untouched 24.04-2.x. The step is done when the rate can be read and set on both phones: the Ace 5's half is.

### The Nothing Phone (1), 2026-12-23: first contact

The maintainer put 24.04-2.3 stable (version 3) back on the Phone (1). Untouched, it has no 120 Hz: the panel's modes
are 60, 120 and 90 Hz, the composer starts in the first, and nothing in Ubuntu Touch asks for another. **No kernel or
device patch is needed**, as the kernel already offers all three. The addon's service is meant for exactly this: one
service, one slider, and the phone's own list of modes. At first it was only read.

- **All 11 system files the addon replaces** (both layers, X11 too) are the versions it was built for.
- **The older interface (HIDL) answered, but the service read nothing from it.** python3-gbinder's reader points into the
  reply without keeping it, and the service kept only the reader: it read freed memory. stone's program held the reply by
  chance. The newer interface (AIDL) had the same mistake and worked on the Ace 5 by luck. Fixed for both in **0.3.1**;
  five of five tries then gave the three modes (60, 120 and 90 Hz, all 1080x2400).
- **Why the tests missed it:** the played composer (`tests/fake_gbinder.py`) kept its replies. It now refuses to be
  read after the reply is gone; 0.3.0 fails with it, 0.3.1 passes. All 109 checks pass on stable and daily.
- **This port's own service** (`display-config.py`) had the mistake too. Fixed in the source, not yet on the Ace 5.
- `sudo` asks for the phone's passcode here, so the maintainer runs the installer in a terminal.

**Installed the same morning** (0.3.1, `--compositor`), the first real installation of the addon:

- `--check` and the installer found the Adreno 642L and all five parts fitting. `gpu-check`: Vulkan 1.3.363, OpenGL 4.6.
- All installed files equal the package's; the X11 files were left out, as asked.
- After the restart all five parts were in use before Lomiri started, the rate service was ready within a second, and
  the unlock was noticed. No crash, no graphics fault in the kernel's log.
- The maintainer moved the slider: no stutter, no flicker. Measured meanwhile on the kernel's own timestamps, while
  System Settings and Lomiri were scrolled:

| Slider | The panel | Frames shown a second while something moved (mean, best) |
| --- | --- | --- |
| 60 | 59.9 Hz | 59, 59.9 |
| 90 | 89.9 Hz | 88, 89.9 |
| 120 | 120.0 Hz | 112, 120.0 |

At 120 Hz most frames came 8.34 ms apart; the lower mean is from single missed frames and the pauses of a finger. There
is no measurement of the untouched system at 120 Hz, as it cannot be switched there.

After the next restart (10:34, for X11, below) the kept 120 Hz came back by itself, set within a second of the service's
start. Not shown yet: the way back after failed boots.

## G4, 2026-12-22: X11 programs on the GPU

`ut-graphics-addon-0.3.0.tar.xz` (8.2 MB, 49 MB unpacked) has this port's X11 work as an option of its own, `install.sh
--x11`, which includes `--compositor`. **Checked on the build computer, then on the Ace 5 from memory.**

**One group of seven files, all or none** (`sets/x11.<release>`):

| File | What | Made from |
| --- | --- | --- |
| `Xwayland` | draws through libhybris, DRI3, lower resolutions | Ubuntu's 23.2.6-1ubuntu0.8, `xwayland-0001` to `0006`. Without UTDeck's own two (`0007`, `0008`) |
| `Xwayland.lomiri` | the start script | new: UBports' adds `-shm` (drawing by the processor) on every Halium phone, unless its device file says otherwise. Ours does not; `XwaylandShm: true` still counts |
| `libmir1server` | landscape screen, opaque windows, fullscreen | this port's six patches |
| qtmir, two libraries | the orientation passed on, fullscreen | this port's five patches |
| `Shell.qml` | Lomiri says how it is turned | this port's patch |
| `qtwebengine-gpu.sh` | keeps browsers off the X server; with DRI3 there, Morph closed at its first page | this port's patch |

- **Mir and qtmir are there twice,** with and without the X11 changes. At boot the group is tried first. If one of its
  files does not fit the system, the ordinary builds of those two are used, as without `--x11`. The copies are named
  by their own sum now, as two of them stand in for the same file.
- **The builds are the known ones.** Mir's library and qtmir's server library are byte for byte this port's own,
  in use on the Ace 5. Xwayland built without our patches equals Ubuntu's (data and tables byte for byte, 49
  bytes of code different, as on 2026-12-02). qtmir's plugin is new, from UBports' newer commit. The five sets
  from before came out unchanged.
- **`compositor/build.sh`** checks the text files against the release's sums and takes them straight from UBports' commits.

**Checked** in UBports' stable and daily root filesystems: 18 new checks (`tests/test_compositor.sh`, `PART=4`), and all 91
older ones. They cover the group in and out of use, one file of it being newer, updates, `--no-x11` and
removal, every symbol, and the start script's options. Xwayland itself was started by that script with that
system's libraries on a Wayland screen in memory, and an X11 program drew into it. There is no Android
driver there, so it fell back to drawing by the processor, as it should.

**On the Ace 5** (22:43 to 23:19, with the maintainer's OK): the seven files and the two other groups from `/tmp`, put in
place by the addon's own program with a gate made for this phone's files. One restart of the display; Lomiri was up
and stable 21 s after it. Different from this port's own files are Xwayland, its start script and qtmir's plugin.
Mir's library, qtmir's server library, `Shell.qml` and the browser setting are the same to the byte.

| Test | Upright | Sideways |
| --- | --- | --- |
| The X screen, and sizes to choose from | 1264x2780, 22 | 2780x1264, 36 |
| `glxgears` (Zink on Turnip) | 118 to 120 fps | 117 fps |
| `vkcube` (Turnip) | right picture | not run |
| Frames of the window's size (`x11-present-scale-test.py`) | 60 of 60 shown without a copy | 60 of 60 |
| A lower mode of the screen's shape (720x1576, 1576x720) | fills the screen | fills the screen |
| 1920x1080 | not run | centred at 2247x1264, black bars left and right |
| A smaller picture in a fullscreen window | fills the screen | fills the screen |
| A borderless window asking for fullscreen as games do | not run | fullscreen, 4 of 4 |

- `gpu-check --x11`: all OK. DRI3 took a program's picture and drew into it (4000 of 4000 sampled pixels each way),
  and refused the three with a wrong pitch, size or layout.
- An opaque window whose pixels have a low alpha was solid.
- The screenshots showed the right colours and edges. No GPU fault, no crash, and Lomiri kept its process.
- In the first sideways run Lomiri itself went back to upright for 3 s, just as the window before it closed, and the new
  window followed it there and back. It did not happen again in three repeats.
- Morph loaded pages and closed in order (the maintainer: "works fine"), with `--display=none` in the session.
- The addon noticed the unlock, 25 minutes after the start, and set its count of unproven boots to 0.

**Not shown, and to be careful with:**

- **Two phones have run it** (since 2026-12-23, below). Two things were measured on the Adreno 750 and 642L only: the distance between a picture's
  rows (the "pitch") that gralloc and Turnip agree on, and how the driver treats pictures without
  transparency (`xwayland-0002`, `0003`). If the pitch differs on another GPU, Xwayland refuses the picture and logs why.
- **Older kernels** (dma-buf heaps came with Linux 5.6) may lack `/dev/dma_heap/system`, where Turnip on the Ace 5 takes
  the memory for shared pictures. With 5.4 and ION it works (below); 4.x has not been tried.
- The start script's change by itself: this phone's device file asks for the GPU anyway.

**On the Nothing Phone (1)** (2026-12-23, 0.3.1, `install.sh --x11`): installed over the running display fixes. After the
restart the group was in use in place of `mir1` and `qtmir`, and the unlock was noticed.

| Test | Upright | Sideways |
| --- | --- | --- |
| The X screen, and sizes to choose from | 1080x2400, 20 | 2400x1080, 33 |
| `glxgears` (Zink on Turnip), at 120 Hz | 114 to 116 fps | 115 fps |
| `vkcube` (Turnip) | right picture | not run |
| Frames of the window's size | 60 of 60 shown without a copy | 60 of 60 |
| A lower mode of the screen's shape (720x1600, 1600x720) | fills the screen | fills the screen |
| 1920x1080 | not run | centred, black bars left and right |
| A smaller picture in a fullscreen window | fills the screen | fills the screen |
| A borderless window asking for fullscreen as games do | not run | fullscreen |

- **The pitch agrees on the Adreno 642L too:** DRI3 took a program's picture and drew into it (4000 of 4000 sampled
  pixels each way), and refused the three wrong ones. An opaque window with a low alpha was solid.
- **An older kernel works:** 5.4 has no `/dev/dma_heap`, only ION, and Turnip uses that. The two test tools in
  `tools/phone-debug/` now do so as well.
- No GPU fault, no crash; Lomiri and Xwayland kept their processes.
- `adbd` crashed once during the tests and came back by itself. It is not part of the addon, and looks like the crash
  the maintainer's adbd !12 is about.
- Morph loaded pages (the maintainer: "works fine"), with `--display=none` in the session; closed and opened again
  without an error, on the GPU's own driver.

**With this, the graphics addon has everything planned for it** but the release itself (G5).

**The porting guide** (`addons/graphics/docs/porting.md`, the same night) says which phones fit, how to try the parts one
by one, what each message means, how to build for another Ubuntu Touch version, and what to report. Its build steps
were followed on UBports' daily release 546: its files are those of stable version 3, but for the names in the
first line, so the package fits both.

## Risks

1. **Hash gates on a moving target.** Every update of Mir, qtmir or Xwayland turns that part off
   until it is rebuilt, and upstreaming will not shrink the list much. Kept in hand by supporting the
   stable release only and by the rebuild script (G3).
2. **24.04-2.x ends.** Layers 2 and 3 are mostly Mir 1 work. Put effort that should last into layer
   1 and the Android addon.
3. **A broken compositor means no screen.** Hence the boot guard, and layer 2 last to become a
   default.
4. **Confined apps.** AppArmor may stop an ordinary click app from reading the addon's driver or
   opening the GPU's device node. Not checked; G1 promises unconfined programs only.
5. **Support.** Addons bring reports from phones we do not have. The report tool and a list of
   tested devices set the expectation.

## Decisions (the maintainer, 2026-12-22)

1. **The second phone: the Nothing Phone (1).** It is an official port on the stable channel, so it can
   test an OTA, and its GPU and VNDK 30 vendor are known from Droidian. It runs Droidian now; going
   back to Ubuntu Touch wipes its data, so that still waits for an OK on the day.
2. **Two repositories:** `ut-graphics-addon` and `ut-android-addon`, with the delivery (A1, A2) in the
   first until the second needs it.
3. **Which builds to support.** The maintainer doubted that 24.04-2.x has a stable channel. It does:
   `24.04-2.x/arm64/android9plus/stable` lists 24 devices, the Nothing Phone (1) among them (version 3,
   published 2026-12-18, root filesystem of 2026-12-08). The Ace 5 and stone are on no UBports
   channel. So the plan stays: compositor fixes for stable, drivers for every channel.
4. **Asking UBports about DRI3:** agreed at first, then held back, since they would not take our patch.
   If it is asked at all, it is as a report in the maintainer's own words.
5. **qtmir !192 and !193** cannot be merged (see "Upstream, since December 2026"). The fixes stay in
   the addon.

## Sources

- The Droidian addons' `docs/design.md` and `docs/porting.md`; stone-droidian's
  `docs/roadmap-07-addons.md`, `docs/android-apps.md` and `docs/android-support-packaging.md`.
- stone-ut's `docs/fixes-for-other-ports.md` and
  `boot/ut-init/rootfs-overlay/usr/lib/stone/display-setup.sh`; UTDeck's
  `docs/ut-deck/graphics-paths.md`.
- This repository: [stage3-display-performance.md](stage3-display-performance.md),
  [stage7-sharing.md](stage7-sharing.md), [stage8-waydroid.md](stage8-waydroid.md).
- systemd's extensions:
  [systemd-sysext(8)](https://manpages.ubuntu.com/manpages/noble/man8/systemd-sysext.8.html).
- UBports' channels: https://system-image.ubports.com/channels.json; device pages:
  https://gitlab.com/ubports/infrastructure/devices.ubuntu-touch.io (`7255f17`).
- qtmir [!156](https://gitlab.com/ubports/development/core/qtmir/-/merge_requests/156),
  [!199](https://gitlab.com/ubports/development/core/qtmir/-/merge_requests/199); lomiri
  [!384](https://gitlab.com/ubports/development/core/lomiri/-/merge_requests/384); xwayland
  [!1](https://gitlab.com/ubports/development/core/packaging/xwayland/-/merge_requests/1); waydroid
  [!37](https://gitlab.com/ubports/development/core/packaging/waydroid/-/merge_requests/37),
  [!38](https://gitlab.com/ubports/development/core/packaging/waydroid/-/merge_requests/38),
  [!39](https://gitlab.com/ubports/development/core/packaging/waydroid/-/merge_requests/39).
- Turnip's GPU range:
  [Collabora, September 2026](https://www.collabora.com/news-and-blog/news-and-events/mesa-on-android-how-we-brought-turnip,-skiavk,-and-cuttlefish-to-ci.html).
