# Stage 3: display, performance and UTDeck

Started 2026-11-27, after stage 4's hardware items ([stage4-hardware.md](stage4-hardware.md)).
Nothing in this document has been run on the phone yet, apart from the read-only checks in "Where
it stands". As in every stage, each write waits for the maintainer's OK at that moment (roadmap D7).

Scope (the maintainer, 2026-11-27): this stage does **everything in
[stage6-new-phone.md](stage6-new-phone.md)**. That file was copied from UTDeck's repository, and its
"stage 6" is UTDeck's numbering, not this port's: all of it is done here, together with the
roadmap's own stage 3 (the display) and the performance work moved here from stage 4 (thermal
profiles). The roadmap's stage 6 is merged into this one. Where code lives in UTDeck's or
dolphin-ut's repository rather than this one, the item says so; the work is still this stage's.

Goal: the display as on Android (120 Hz pacing, the 60/90/120 Hz switch, the camera cutout); the
GPU, CPU and thermal behaviour under load; UTDeck running here (Turnip on the Adreno 750, Wine and
DXVK, a Direct3D 11 game measured), dolphin-ut running here; the display following games (the
refresh rate by frame cap, then Q-Sync); X11 drawn with the GPU; and two new ideas evaluated
(NTSync, an NPU upscaler).

Rules (roadmap D7, UTDeck's `CLAUDE.md`): live tests first, fixes into the repository after;
hardware values stay at the vendor's (GPU and CPU frequency tables, thermal limits, panel timings
and voltages, the device tree). Stage 4's item 13 is the one recorded exception
(`vblankoffdelay`), made on a measurement.

Done when:
1. the panel switches 60/90/120 Hz from System Settings, Lomiri scrolls at the panel's rate, and
   the cutout is set;
2. the vendor's thermal profiles can be chosen;
3. Turnip runs on the Adreno 750 over KGSL and presents to Lomiri; UTDeck's runtime and app are
   installed and a Direct3D 11 game is measured with the overlay against the Nothing Phone (1)'s
   numbers; dolphin-ut runs;
4. the refresh rate follows a game's frame cap (level 1), and Q-Sync works in a game or has a
   recorded reason (level 2);
5. X11 is drawn with the GPU (Xwayland with libhybris glamor), and OpenGL inside X11 programs has
   a result or a recorded reason;
6. NTSync and the NPU upscaler each have a recorded decision, with numbers where they were tried.

## Terms used here

The terms of [stage6-new-phone.md](stage6-new-phone.md) (Halium, HAL, GKI, KMI, KGSL, Turnip, zink,
composer, VRR, Q-Sync, Xwayland, glamor, GBM, DRI3) apply. A few more:
- *vsync* = the panel's once-per-refresh signal; *vblank* = the kernel's name for it. *Present
  fence* = a marker the composer signals when a frame is on the panel.
- *governor* = the kernel code that picks a clock frequency from the load (`walt` for the CPUs here,
  `msm-adreno-tz` for the GPU).
- *thermal-engine* = Qualcomm's daemon that lowers clocks as parts heat up, by rules from the
  vendor's configuration; a *thermal profile* is a set of those rules (Android picks one per mode,
  for example a game mode).
- *perf HAL* = Qualcomm's (and OnePlus's) service that raises clock floors for a moment when
  Android says something happens (a touch, an app start).
- *UBWC* = Qualcomm's compressed buffer layout; a reader that expects plain (linear) pixels sees
  garbage in it.
- *android_wlegl* = libhybris' Wayland protocol for sharing Android graphics buffers between a
  client and Lomiri; UTDeck's Turnip patch presents through it.
- *LFC* = low frame rate compensation: below the panel's VRR minimum, each frame is shown twice.
- *NTSync* = a kernel driver (`/dev/ntsync`, Linux 6.14) that implements Windows' synchronization
  objects (events, mutexes, semaphores) in the kernel, so Wine does not ask its server for each
  wait. *fsync* is the older way, built on the `futex_waitv` system call (Linux 5.16).
- *wineserver round trip* = a request from a game to Wine's server process and its reply.
- *NPU* = the neural processing unit; on Snapdragon it is the Hexagon processor's tensor part
  (HTP, version 75 on the 8 Gen 3), reached through FastRPC (calls from Linux into the DSP).
  *QNN* = Qualcomm's AI Engine Direct runtime, which runs neural networks on it.
- *FSR 4* = AMD's upscaler with a neural network: the game renders at a lower resolution, the
  network rebuilds the full one. *OptiScaler* = a tool that swaps a game's upscaler (DLSS, FSR 2/3,
  XeSS) for another.

## Where it stands (2026-11-27)

Read-only, on the running port:

| Area | State |
| --- | --- |
| Lomiri | on the panel with touch, GPU acceleration, rotation, brightness, screen off and on (stage 2) |
| Network shell | ssh over Wi-Fi from the first boot (stage 2); Wi-Fi stays up with the screen off (stage 4, item 11) |
| Refresh rate | 120 Hz (`1264x2780x120cmd`, a command mode panel); 60 and 90 offered by the panel; no switch |
| Camera cutout | not set: [OP5D2BL1.yaml](../overlay/system/etc/deviceinfo/devices/OP5D2BL1.yaml) says "set in stage 3" |
| Display cost | `crtc_event` fixed (stage 4, item 13: 0.8 % of a core); Mir keeps HWC vsync on whenever the display is on |
| Mir's Android platform | the same build as stone's (`mir1-platform-graphics-android2-16` `1.8.0~20260320103600.20~72f96d2+ubports24.04.2`), so stone's 120 Hz findings may apply as they are |
| Q-Sync | the panel's minimum is 30 Hz, `qcom,qsync-enable` set ([stage0-probe.md](stage0-probe.md), item 7); the vendor's display config service has `setQsyncMode` |
| CPU | 8 cores in four clusters: `policy0` (cpu 0-1, 2.27 GHz), `policy2` (cpu 2-4, 3.15 GHz), `policy5` (cpu 5-6, 2.96 GHz), `policy7` (cpu 7, 3.30 GHz); governor `walt` |
| GPU | Adreno 750 v2, 231 to 903 MHz in 12 steps, governor `msm-adreno-tz` |
| Thermal | `thermal-engine-v2` and the thermal HAL run; 104 thermal zones |
| Perf services | `vendor.qti.hardware.perf2-hal-service`, `vendor.oplus.hardware.performance-service`, the power HAL and `qspmhal` run; nothing on the Ubuntu side calls them |
| Memory | 11.5 GB; zram swap 6 GiB; cgroup v2 with `cpuset cpu io memory` |
| Kernel | `6.1.175-halium`, `CONFIG_PREEMPT=y`, `HZ=250`; `futex_waitv` present (fsync possible); no NTSync (6.1 predates it) |
| Device access for phablet | `/dev/kgsl-3d0` 0666; `/dev/dma_heap/system` 0444 (allocation works read-only, as on Android); `/dev/uinput` root:plugdev 0660, phablet is in plugdev |
| Measuring | `/sys/class/drm/sde-crtc-0/` has `measured_fps` and `vsync_event`, as stone's |
| NPU | the vendor's FastRPC driver (`/dev/adsprpc-smd`, system:system 0664, and `-secure`), `cdsprpcd` running, `fastrpc_shell_unsigned_3` in `/vendor/dsp/cdsp`; no QNN libraries in the vendor partition |
| Firmware | the crDroid 12.12 build and the ColorOS firmware recorded in stage 0; the phone's updates stay off (roadmap, risk 3) |

## Part A: the display

### 1. Measuring tools and a baseline

Goal: every later item measured the same way, before and after.

Planned steps:
1. Port stone's tools: `tools/phone-debug/fps-panel.py` (the panel's vsync period and committed
   frames from `sde-crtc-0`, GPU busy and clock from kgsl, CPU clocks, once a second) and
   `fps-probe.qml` (a full-screen animating test app). Paths checked above.
2. Add the battery current (`current_now`, mA on this driver) and the power, as in stage 4's
   `vblank-power.py`, so each change also gets a power number.
3. Baseline: scrolling the app drawer and System Settings, the test app, a still screen; frames on
   the panel, GPU clock, CPU load, current.

Implementation notes (2026-11-27):
- `tools/phone-debug/fps-panel.py`: stone's, with the battery's current and power on every line and
  their means in the summary (marked "not valid" on a charger), and the `VSYNC=` line read on its
  own (this driver's `vsync_event` has a second line, `AVR_STATUS=`); the CPU clusters listed
  `policy0`, `policy2`, `policy5`, `policy7` (the folder also holds a `boost` file).
- `fps-probe.qml`: stone's test app, unchanged. `fps-test.sh`: stone's phases and its root clock
  comparison, with a GPU floor of 578 MHz (a step of this GPU's table) in place of stone's 490.
- `fps-baseline.sh`: the baseline's phases with the phone's vibrator as the cue
  (`com.lomiri.hfd.Vibrator.vibrate`, system bus), so no terminal is needed while scrolling: idle
  10 s, the test app 12 s, the app drawer 20 s, System Settings 20 s.
- Checked on the phone: the sysfs files exist (`gpu_busy_percentage`, `gpuclk`,
  `devfreq/mod_percent` = 100, `card0-DSI-1/modes`), Lomiri is `lomiri-full-greeter.service` (as
  stone's), the vibrator answers; `fps-panel.py` runs (screen off: no vsyncs, as expected).

Baseline (2026-11-27, `fps-baseline.sh`; the maintainer: unplugged, automatic brightness off, the
phone untouched except when scrolling; 120 Hz, `vblankoffdelay=0`, stock governors):

| Phase | Frames on the panel per second | GPU | CPU clusters (MHz) | Power |
| --- | --- | --- | --- | --- |
| Idle, home screen (10 s) | 0 (nothing to commit) | idle, 231 MHz | idle | 88 mA, 396 mW |
| Test app (12 s) | 112 to 118 | 231 MHz, 53 to 59 % busy | low | 152 mA, 677 mW |
| App drawer, scrolling (20 s) | **116 to 120**, mean 119.0 | 231 MHz, 55 to 59 % | `cpu0` 0.8 to 1.7 GHz, the others at their floor | 342 mA, 1,523 mW |
| System Settings, scrolling (20 s) | **40 to 47** (one second 94), mean 47.0 | 231 MHz (twice 310), 35 to 54 % | `cpu0` 0.6 to 1.25 GHz, the others at their floor | 285 mA, 1,271 mW |

The panel's vsync was 8.32 ms (120.2 Hz) in every phase. The test app's own counter said 60 frames
a second with at most 10 ms between frames, which cannot both be true: the same undercount stone
found (its QML `frameSwapped` counter); the panel's 112 to 118 are its real rate.

What it says:
- Lomiri itself reaches the panel's rate: the app drawer at 116 to 120. Stone's 60 fps limit (the
  system compositor's present-fence wait) does not show here, so item 2's fix may not be needed;
  item 2's first step is done.
- Apps are where it falls short: System Settings at 40 to 47 while the GPU sits at its lowest clock
  half busy and the big CPU clusters stay at their floor. So the limit is on the CPU side of the
  app (its main or render thread on a slow core, or the governor not ramping), not the panel or
  Mir. Items 6 (governor) and 8 (boost) take it up, with a sample of the app's threads while it
  scrolls.
- Power with the screen on: 0.4 W still, 1.3 to 1.5 W scrolling.

### 2. 120 Hz pacing in Mir

Goal: Lomiri at the panel's rate while scrolling (stone reached 95 to 103 fps of 120).

What is known: on stone, `RealHwc2Wrapper::set()` in Mir's Android platform waited for the previous
frame's present fence, which cost a whole vsync per frame with Qualcomm's composer, so the system
compositor never passed 60 fps (stone's `roadmap-hardware-2.md`, item 11). The same Mir build runs
here.

Planned steps:
1. Measure with item 1's tools: if the app drawer stops near 60 fps on a 120 Hz panel, it is the
   same wait.
2. Then the fix from stone's source patch
   (`stone-ut/tools/upstream/mir-android2-platform-0001-server-dont-block-on-the-previous-frames-present-fence.patch`):
   a rebuilt `graphics-android2.so.16` in the overlay, as `tools/upower/` rebuilds `upowerd`, rather
   than stone's byte patch at boot. The same rebuild carries item 18's commit change later.
3. The GPU governor next (item 6), since stone needed both.

### 3. The 60/90/120 Hz switch

Goal: System Settings > Brightness offers 60, 90 and 120 Hz, as stone's offers 60 and 120.

What is known: stone switches through the composer's `vendor.display.config@2.0::IDisplayConfig`
(hwbinder) with its `display-mode.py`; this vendor's display config service is AIDL
(`vendor.qti.hardware.display.config.IDisplayConfig`, clients V2 to V11 in `/vendor/lib64`). Mir
reads the rate only when it starts, so a switch restarts the display stack, as on stone.

Planned steps:
1. Read which interface this composer offers, then port stone's `display-mode.py`,
   `stone-refresh-rate` and the System Settings section to it.
2. Check each mode for flicker or a wrong panel rate after a cold boot (stone's 60 Hz flicker came
   from its video mode panel's refresh command; this panel is command mode, so a different check:
   the panel's `measured_fps` and the TE rate per mode).
3. Keep the switch callable without System Settings: item 17 drives it from a game's frame cap.

Scope (the maintainer, 2026-11-27): not stone's way (a saved choice applied by restarting the
display stack). The targets are (1) the refresh rate slider in System Settings (to be written; the
vendor's back end exists) switching the panel **live**, and (2) Q-Sync (item 18), which needs the
same live path.

### What each layer can do (2026-11-27)

| Layer | What it offers |
| --- | --- |
| Mir's Android platform (`mir1-platform-graphics-android2-16`, the same build as stone's) | one mode only: `RealHwc2Wrapper::display_configs()` returns the active config (the listing code is commented out), `set_active_config()` does nothing; the mode's rate is read once, at start |
| Halium's `libhwc2_compat_layer.so` (in the GSI, `/system/lib64`) | `hwc2_compat_display_get_active_config` (the **current** config with its vsync period), no call to list or set configs |
| The vendor's `vendor.qti.hardware.display.config.IDisplayConfig/default` (AIDL, V11; no HIDL `vendor.display.config@2.0` on this vendor) | `setActiveConfig`, `getActiveConfig`, `getConfigCount`, `getDisplayAttributes`, `getSupportedDisplayRefreshRates`, `setQsyncMode`, `controlQsyncCallback`, and 50 more |
| qtmir's `mirserver` plugin (Lomiri, Qt 5.15) | reads each mode's refresh rate from Mir and passes a change on to Qt (`handleScreenRefreshRateChange`) |
| qtubuntu's `ubuntumirclient` plugin (apps, Qt 5) | the same, from `mir_output_mode_get_refresh_rate`, with change handling |

The transaction numbers of `IDisplayConfig` V11 were read from the vendor's own client library
(`vendor.qti.hardware.display.config-V11-ndk.so`: each `BpDisplayConfig` method passes its number
to `AIBinder_transact`; the argument order from its `AParcel_writeInt32` calls): 4
`getConfigCount(DisplayType)`, 5 `getActiveConfig(DisplayType)`, 6 `setActiveConfig(DisplayType,
int)`, 7 `getDisplayAttributes(int config, DisplayType)`, 39 `setQsyncMode`, 42
`controlQsyncCallback`, 45 `getSupportedDisplayRefreshRates`, 48 `isSupportedConfigSwitch`. The
panel is `DisplayType` 1 (PRIMARY). Read with the container's `/system/bin/service call`:

| Config | Vsync period | Rate | Size |
| --- | --- | --- | --- |
| 0 (active at boot) | 8,333,333 ns | 120 Hz | 1264x2780 |
| 1 | 16,666,666 ns | 60 Hz | 1264x2780 |
| 2 | 11,111,111 ns | 90 Hz | 1264x2780 |
| 3 | 8,333,333 ns | 120 Hz | 1264x2780 (the kernel's mode list has 120 twice too) |

`getSupportedDisplayRefreshRates`: 120, 60, 90.

### Live switch under the running Lomiri (2026-11-27)

`tools/phone-debug/refresh-switch-test.sh` (root): `setActiveConfig` through the vendor service, 12 s
per phase, the maintainer scrolling the app drawer throughout, `fps-panel.py` sampling:

| Phase | Config | Panel vsync | Committed per second | The maintainer |
| --- | --- | --- | --- | --- |
| 1 | 0 (120) | 8.32 ms | 116.5 to 119.9 | smooth, as before |
| 2 | 1 (60) | 16.64 ms | 59.1 to 60.0 | much less smooth |
| 3 | 2 (90) | 11.10 ms | 89.2 to 90.0 | between the two |
| 4 | 0 (120) | 8.32 ms | 119.1 to 120.0 | smooth |

Every call answered OK, the switch took effect at once, no flicker, and Lomiri committed a frame on
every refresh at each rate. So the panel side of a live switch works with the vendor's service as it
is. What does not follow is Mir and what sits on it:

- **Apps' animations run at twice the real speed, at any rate (an existing bug, not caused by the
  switch).** A test app (`anim-speed.qml`: 360 degrees in 2,000 ms, so 180 degrees a second)
  measured **360 degrees a second** at 120 Hz and at 60 Hz. Qt's log: "Animation Driver: using
  vsync: 16.67 ms", and about 120 frames rendered a second: Qt 5's threaded render loop steps
  animations by a fixed 16.67 ms per frame because the app's screen reports no refresh rate (stone's
  probe printed `Screen.refreshRate=0.00` too), and frames every 8.33 ms sit exactly on its "too
  fast" limit (half the step), so it never falls back to its timer. With `QSG_RENDER_LOOP=basic`
  (timer-driven) the same app measured 180.0 degrees a second at both rates, but rendered only about
  62 frames a second, so that is not a fix.
- **At 60 Hz, apps still render about 120 frames a second**: Lomiri still paces its clients at the
  120 Hz it read at start, so half the frames are drawn and dropped.
- Lomiri's own animations: stone measured Lomiri's driver at 8.33 ms (it gets 120 from Mir through
  qtmir); after a live switch it keeps that step until Mir publishes a new rate. Not measured here yet.

### Design (agreed with the maintainer, 2026-11-27)

1. **Back end**: a small system service around the vendor's `IDisplayConfig` (set and read the
   mode, list the rates; later Q-Sync), the one place that System Settings, item 17 and item 18 call.
2. **Mir**: a patch to Mir's Android platform (rebuilt as stone rebuilt it): when the composer's
   active config changes, read it again through the compat layer's `get_active_config` and publish a
   display configuration change; qtmir already turns that into Lomiri's new refresh rate.
3. **Apps**: find where the refresh rate is lost between Lomiri and its clients, and fix it there.
4. **UI**: the refresh rate slider in System Settings (60, 90, 120), calling the service.

Started with step 3 (read-only, and it fixes a bug users see today).

### Step 3: where apps lose the refresh rate (2026-11-27)

- Not in the servers: `mirout` against the system compositor (`/run/mir_socket`) and against Lomiri
  (`/run/user/32011/mir_socket`, the server apps connect to) both print `1264x2780 120.00*+` for the
  panel. So an app is told 120.
- In qtubuntu's `ubuntumirclient` plugin (the apps' Qt platform plugin; UBports `qtubuntu`, the
  installed `qtubuntu-android` 0.66 is commit `b4f0209`, and `src/ubuntumirclient/qmirclientscreen.*`
  is unchanged from it to `main` `977a4c0`), two bugs:
  1. `QMirClientScreen` stores the rate (`mRefreshRate = mir_output_mode_get_refresh_rate(mode)` in
     `updateMirOutput()`) but **does not override `refreshRate()`**, so Qt asks the base class,
     `QPlatformScreen::refreshRate()`, which returns 60. Every Qt 5 app believes its screen is 60 Hz,
     whatever Mir says: on a 120 Hz panel its animations run at twice the real speed.
  2. In `updateMirOutput()`, the "old" values (`oldRefreshRate`, `oldScale`, `oldFormFactor`,
     `oldGeometry`) are taken **after** the new ones are written, so they always equal the new ones
     and no change is ever passed on to Qt (`handleScreenRefreshRateChange`, the geometry and scale
     signals). A later live rate change would not reach the app even with bug 1 fixed.
- Lomiri's side (qtmir's `mirserver` plugin) has neither bug: it overrides `refreshRate()` and
  compares before it writes.

Fix (planned): a qtubuntu patch (both bugs), built for the Qt 5 plugin (and the Qt 6 one, same
source), tested first on one app through `QT_PLUGIN_PATH` without touching the installed plugin.
Expected: Qt's "Animation Driver: using vsync: 8.33 ms" and 180 degrees a second in
`anim-speed.qml` at 120 Hz. After a live switch, Qt 5's animation driver keeps the step it read at
start, but falls back to its timer when frames come at more than 1.5 times that step (at 60 Hz,
16.7 ms against 8.33): to be measured, with step 2 (Mir) in place.

Implementation (2026-11-27): `tools/qtubuntu/` builds the Qt 5 plugin as `tools/qtubuntu-camera/`
builds the camera plugin: qtubuntu at `b4f0209` plus
`qtubuntu-0001-QMirClientScreen-report-the-output-s-refresh-rate-to-Qt.patch` (`refreshRate()`
overridden, the rate starting at Qt's 60 until Mir's arrives; the old values taken before the
update; the change signals skipped when called from the constructor, before Qt has a `QScreen`),
cross-built in Docker with qmake and `PLATFORM_API_TOUCH`, as `debian/rules`, against Qt's GLES
variant as on the phone (`libqt5gui5-gles` 5.15.13). The content hub and URL dispatcher libraries
pull Lomiri's application stack, which cannot be installed in a cross image, so the image unpacks
those four packages without their dependencies. Output:
`overlay/system/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms/libqpa-ubuntumirclient.so`, sha256
`a4c48278...`, the same from two builds; it links the same libraries as the packaged plugin.

Live (2026-11-27, `anim-speed2.qml`, the panel at 120 Hz, the patched plugin for that one app through
`QT_PLUGIN_PATH`, `QT_DEBUG_PLUGINS` showing which file loaded):

| Plugin | Qt's animation step | Rotation (180 degrees a second expected) |
| --- | --- | --- |
| packaged | "using vsync: 16.67 ms" | 359.3 to 360.7 degrees a second |
| patched | "using vsync: **8.33 ms**" | **179.6 to 180.4** degrees a second |

The Qt 6 plugin (`qtubuntu-qt6`) has the same source; which apps use it is checked before it is
built too.
(Built 2026-12-03, for Morph: items 19 and 20, "Morph's Qt 6 plugin at the panel's refresh rate".)

Image: `ubuntu.img` `9e240d6c...`, `userdata-ut.img` `d9516f58...` (the patched plugin checked inside
it, `a4c48278...`). To check after its reboot: apps' animations at their real speed (half what they
were), `anim-speed2.qml` at 180 degrees a second without `QT_PLUGIN_PATH`.

After its reboot (2026-11-27): the installed plugin is the patched one (`a4c48278...`); `anim-speed2.qml`
with no overrides: Qt's step 8.33 ms, **179.8 to 180.2 degrees a second**. The app's own QML
`frameSwapped` counter now counts **120** frames a second instead of 60: the undercount found in item 1
(and on stone) was this bug too. The rest as before (`vblankoffdelay` 0, QMS, Wake-on-WLAN).

### Step 2: Mir follows a live switch (2026-11-27)

What is missing: Mir reads the panel's mode once. The compat layer has no call to list or set
configs, and passes on only three composer callbacks (vsync, hotplug, refresh), not the composer's
"vsync period changed" event. But the vsync timestamps already arrive in Mir, and the compat
layer's `get_active_config` gives the current config with its vsync period.

Patch (`tools/mir-android2-platform/mir-android2-platform-0001-android-read-the-display-configuration-again-when-the-refresh-rate-changes.patch`,
on `72f96d2`, the installed build: the packaged `graphics-android2.so.16` is stone's stock
`146cf674...`): `mga::Display::on_vsync` watches the primary output's vsync intervals; when 8 in a row
agree with each other (within 5 %) but not with the configured period (by more than 10 %), it marks
the configuration dirty through the existing hotplug path (`on_hotplug()`, outside the vsync lock),
so Mir reads the active config again from the composer and passes the change on as a display
configuration change; at most every 2 s. One missed vsync or the gap while the display is off does
not make such a streak, nor do a variable refresh rate's varying intervals (item 18). It logs "vsync
every X ms, configured Y ms: reading the display configuration again". The configured period is kept
in an atomic, set at start and at every configuration read.

Build: `tools/mir-android2-platform/build.sh` (stone's cross-build, with stone's Dockerfile), output
`overlay/system/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16`, sha256
`a9545ed2...` with patch 0001 alone, the same from two builds (with 0002 below: `60769f0e...`); 528 KB against the package's 463 KB (Debian builds with
link-time optimization; the exported entry points are the same).

Live (2026-11-27; the module bind-mounted over the packaged one and lightdm restarted, the maintainer
agreeing):
- First try: the compositor did not start ("Failed to load module ... failed to map segment from
  shared object"): `/run` is `noexec`, and a file bind-mounted from it keeps that. The packaged module
  was put back and lightdm started again; the second try used a tmpfs of its own, without `noexec`.
- The switch, unlocked, with the patched qtubuntu (step 3) installed:

| State | System compositor (`mirout`, `/run/mir_socket`) | Lomiri (`/run/user/32011/mir_socket`) | A new app: Qt's step, frames per second, degrees per second |
| --- | --- | --- | --- |
| 120 Hz | 120.00 | 120.00 | 8.33 ms, 120, 180 |
| `setActiveConfig` 60 | **60.00** (log: "vsync every 16.65 ms, configured 8.33 ms", 0.2 s after the call) | **60.00** | **16.67 ms, 60, 180** |
| `setActiveConfig` 120 | 120.00 ("vsync every 8.32 ms, configured 16.67 ms") | 120.00 | 8.33 ms, 120, 180 |

- An app already running when the rate changes (`anim-speed3.qml`, started at 120, switched to 60 after
  5 s): 120 frames and 180 degrees a second, then Qt's "animation driver switched to timer mode",
  one second at 171.4 degrees, then **60 frames and 180.0 degrees a second**. So a running app follows
  too, through Qt 5's own fallback.
- In the first run Lomiri still showed 120 after the switch: Lomiri had been started before the
  compositor restart; it restarted when the maintainer unlocked, and from then on it followed.

So with steps 2 and 3, a live switch reaches the whole stack: the panel, the system compositor,
Lomiri and apps; apps render only the frames the panel shows, and animations keep real time.

### Step 1: the service (2026-11-27)

What the service has to deal with, found on the way:
- **A switch waits for a frame.** `setActiveConfig` takes effect at the composer's next commit. On a
  still screen nothing is composed, so the panel kept its old mode: 8 s on the idle home screen
  without a change (`vsync-watch.py`, the vsync period every 250 ms), and the two switches of an
  earlier idle test landed at 19:17:00 and 19:18:00, when the indicator clock was redrawn. In the
  first live test the maintainer was scrolling, so the switch was immediate.
- `refreshScreen` (transaction 11) makes the composer ask its client for a frame (`onRefresh`; the
  compat layer passes it on), which Mir ignored (`on_refresh()`: "Could be used later"). Mir composes
  only when the scene changes or the compositor starts, and its Android platform answers every
  configuration apply "in place" (`apply_if_configuration_preserves_display_buffers` true unless an
  external display comes or goes), so its hotplug path forces no frame (Mir 1.8.2's
  `MediatingDisplayChanger::apply_config` stops and starts the compositor only for an apply that is
  not in place).
- **Patch 0002** (`tools/mir-android2-platform/mir-android2-platform-0002-android-answer-the-composer-s-refresh-request-with-a-redraw.patch`):
  `on_refresh()` marks a redraw as requested and goes through the hotplug path (at most every
  250 ms, not from the composer's own callback); that one apply then answers "not in place", so the
  compositor is stopped and started, and composes a frame. Module with 0001 and 0002: `60769f0e...`.
- Live (2026-11-27; lightdm restarted with the module, the maintainer agreeing; the first attempt to
  swap the bind mount failed, "target is busy", before anything was restarted; stopping lightdm
  first, then a lazy unmount, worked): on the still home screen, **0 redraw requests from the
  composer in 60 s** (one at the compositor's start), and with `setActiveConfig` plus
  `refreshScreen` the panel switched **within 250 ms** both ways (120 to 60, 60 to 120), the system
  compositor and Lomiri following.
- Screen off and on: not tested yet (repowerd's `setScreenPowerMode` answered `false` from adb).

The service, `overlay/system/usr/libexec/giuliac/display-config.py` (`giuliac-display.service`, root,
after `lxc-android-config.service`): the vendor's `IDisplayConfig` through libgbinder from the Ubuntu
side (as `keymint-shared-secret.py` talks to KeyMint), no container hop. At start it waits for the
service, reads each config's vsync period and maps the rates to configs (60 Hz config 1, 90 Hz
config 2, 120 Hz config 0; the second 120 Hz config is left out), and sets the saved rate. On the
system bus as `io.giuliac.Display1` (`/io/giuliac/Display1`; the name is the port's own, to rename
if it goes upstream): properties `RefreshRates` (`au`) and `RefreshRate` (`u`, read from the
composer's active config), method `SetRefreshRate(u)` (only the panel's rates; `setActiveConfig`,
`refreshScreen`, a check of the active config, `PropertiesChanged`), the choice kept in
`/var/lib/misc/giuliac-refresh-rate` (on Ubuntu Touch's persistent writable list). D-Bus policy
`overlay/system/usr/share/dbus-1/system.d/io.giuliac.Display1.conf`: root owns the name, any local
user may call it.

Live (2026-11-27; the policy through a tmpfs copy of `/usr/share/dbus-1/system.d` and a D-Bus
`ReloadConfig`, the service as a transient unit), as phablet with `busctl`, the screen still:

| Call | `RefreshRate` | Panel | System compositor | Lomiri | Saved |
| --- | --- | --- | --- | --- | --- |
| (start) | 120 | | | | |
| `SetRefreshRate 60` | 60 | 60.1 Hz | 60.00 | 60.00 | 60 |
| `SetRefreshRate 90` | 90 | 90.1 Hz | 90.00 | 90.00 | 90 |
| `SetRefreshRate 120` | 120 | 120.2 Hz | 120.00 | 120.00 | 120 |
| `SetRefreshRate 75` | refused: "75 Hz is not one of the panel's rates [60, 90, 120]" | | | | |

To check after the image: the saved rate set at boot; screen off and on; a click app's access (UTDeck is
confined by AppArmor, with D-Bus mediation since stage 4's item 10) when item 17 comes.

Image: `ubuntu.img` `010d75cc...`, `userdata-ut.img` `6e78f90d...` (checked inside it: the Mir module
`60769f0e...`, the qtubuntu plugin `a4c48278...`, `display-config.py` 755, the D-Bus policy, the unit and
its `multi-user.target.wants` link).

After its reboot (2026-11-27): `giuliac-display.service` active at 5.5 s, "panel rates: 60 Hz
(config 1), 90 Hz (config 2), 120 Hz (config 0)", the saved 120 set at 6.6 s; `RefreshRates` 60 90
120; both rebuilt modules installed (Mir `60769f0e...`, qtubuntu `a4c48278...`); the rest as before
(`vblankoffdelay` 0, QMS, Wake-on-WLAN; only `console-setup` failed, as at every boot).
- **The saved rate at start**: 60 set through the service (saved), the service stopped, the panel set to
  120 directly, the service started: "refresh rate 60 Hz (was 120 Hz)", the panel, the system
  compositor and Lomiri at 60. (One sample right before, with the service stopped, still read 60 after
  the direct switch to 120; a repeat switched within 500 ms, with Mir's redraw logged: not explained,
  most likely the 2 s median taken across the switch.)
- **Screen off and on** (the maintainer, the power button, at 60 Hz): still 60 afterwards (panel
  16.65 ms, the service, the system compositor and Lomiri); the composer asked for one redraw at
  screen on, which Mir answered.
- Set back to 120 (saved).

Steps 1 to 3 of the design done; step 4 (the slider in System Settings) next.

### Step 4: the slider in System Settings (2026-11-27)

stone's section (`stone-ut/.../usr/share/stone/settings/RefreshRate.qml`) offered two choices and
then "the new rate takes effect when the display restarts". Here the switch is live, so the
section is a slider that switches when it is let go:
- `overlay/system/usr/share/giuliac/settings/RefreshRate.qml`: "Refresh rate:", a Lomiri `Slider`
  from the lowest to the highest of the service's `RefreshRates` (60 to 120 here), the value to the
  right ("120 Hz", the rate it would snap to while it is dragged), and a caption ("Higher rates
  make scrolling and animations smoother, and use more battery."). On release it snaps to the
  nearest rate and calls `SetRefreshRate`; it reads the state again from the answer. Hidden when the
  service does not answer or offers only one rate.
- `overlay/system/usr/share/giuliac/settings/refresh_rate.py` (pyotherside, as stone's section):
  `state()` and `set_rate(hz)` over the system bus (`python3-dbus`).
- `patches/lomiri-system-settings/0001-Brightness-refresh-rate-slider.patch`: a `Loader` for the section
  after the brightness controls (after "Adjust automatically"), applied by `tools/build-rootfs.sh` to
  the root filesystem's own `qml-plugins/brightness/PageComponent.qml` (the same as the phone's), no
  fuzz.

Live (2026-11-27; test copies in a tmpfs, the page bind-mounted): the maintainer: "The slider works,
snaps cleanly and switches instantly." The service's log: 60, 90, 120 in turn; ends at 120 (saved).

Image: `ubuntu.img` `a3ba62ff...`, `userdata-ut.img` `72d96390...` (checked inside it: the patched
Brightness page with the `Loader`, `RefreshRate.qml` and `refresh_rate.py`, the APN database beside them in
`/usr/share/giuliac/`). To check after its reboot: the section from the installed files, and item 3 done.

After its reboot (2026-11-27): no test mounts left; the installed page loads the section, its back end answers
`{'available': True, 'rates': [60, 90, 120], 'rate': 120}`; the maintainer: the slider appears and switches.
**Item 3 done.**

### Item 3: a black screen after a wake (2026-11-28)

The maintainer: the screen stays completely black; USB connects and the fingerprint glow shows, nothing
else responds (seen the day before too). Seen live in that state: the panel on (`dpms` On, backlight 866),
vsync events still coming, but the last frame retired to the panel 204 s earlier, at the moment of a
wake (power key at 1215.67 s; the last retired frame 1215.93 s); Lomiri, Mir's system compositor (its
`Mir/Comp` thread) and the composer's worker threads all waiting on futexes. The system compositor's log
(`/var/log/lightdm/unity-system-compositor.log`): "the composer asked for a redraw", then patch 0002's
"redraw requested: restarting the compositor" and a new GL renderer, and nothing after: the restart a
minute earlier had ended with "New display configuration", this one never did.

Patch 0002 restarted Mir's compositor on every redraw request from the composer, and the composer asks
for one each time it turns the panel on: of 17 requests in that boot, 4 came 10 to 50 ms after a power
key press, 2 after the display service's mode switches (what the patch is for), 3 without a visible
cause; 16 restarts, one of which (at a wake) hung. On a wake Mir composes anyway, so the restart is not
needed there.

Fix (patch 0002, `tools/mir-android2-platform/mir-android2-platform-0002-...patch`, rebuilt: module
`fc921e4d...`, was `60769f0e...`): `configure_locked` notes when it changes the primary display's power
mode (before it calls the composer, which asks for the frame while turning the panel on), and
`on_refresh` does not answer requests within 1.5 s of that ("the composer asked for a redraw while the
display's power changed: not needed"); otherwise as before (at most every 250 ms). The time is an atomic,
so the composer's callback takes no lock for it.

Live (lightdm stopped, the module bound from a tmpfs of its own, lightdm started; the phone came back
from the black screen with it): `tools/phone-debug/wake-test.py` presses a virtual power key (uinput;
every key device is a logind power switch here) 30 times off and on and checks the panel after each wake:
**30 of 30 wakes with new frames**; 30 redraw requests, all 30 skipped, no compositor restart (before:
a restart at each). (repowerd's `setScreenPowerMode` answers false and changes nothing, so it cannot
drive such a test.) A mode switch on a still screen still reaches the panel: a 30 fps cap request
(60 Hz) moved the vsync from 8.32 to 16.64 ms with a new frame retired, back to 8.32 ms at release, one
compositor restart for each switch.

Image: `ubuntu.img` `717162ce...`, `userdata-ut.img` `fa75c066...` (the module checked inside it).

### 4. The camera cutout

Goal: indicators skip the front camera and the rounded corners (stone release item 16).

Planned steps: take `config_mainBuiltInDisplayCutout` from the vendor's framework overlay, turn it
into `DisplayCutoutsCollapsed` and `DisplayCutoutsExpanded` rectangles in physical pixels in
`OP5D2BL1.yaml`, test with `device-info get` and a restart of Lomiri, as stone did.

### Item 4: the top panel and the camera (2026-11-28)

The maintainer: the top bar is at about 65 % of the right height. Lomiri's default panel is 3 grid
units, 84 px at `GridUnit: 28`; `OP5D2BL1.yaml` set none of the cutout keys (stone's release item 16:
`CollapsedPanelHeight`, `DisplayCutoutsCollapsed`, `DisplayCutoutsExpanded`, in physical pixels).

The values, from OnePlus's framework overlay `/odm/overlay/OPlusFrameworksResTarget.apk` (its
`resources.arsc` read with a small parser; the device's own overlay from crDroid and the other
framework overlays have none of them):

| Resource | Value | On this panel (1264 x 2780, 3.5 px per dp, 361 dp wide) |
| --- | --- | --- |
| `status_bar_height_portrait` | 40 dp (default), 35.56 dp (sw320dp), 40 dp (sw360dp), 45.67 dp (sw411dp) | sw360dp applies: 140 px |
| `config_mainBuiltInDisplayCutout` | `M 0,79 M -35,79 A 35,32 0 1,0 35,79 A 35,32 0 1,0 -35,79 Z` (pixels: no `@dp`) | an ellipse 70 x 64 px centred at x 632, y 79: x 597 to 667, y 47 to 111 |
| `config_mainBuiltInDisplayCutoutRectApproximation` | `M -38,0 L -38,140 L 38,140 L 38,0 Z` | x 594 to 670, y 0 to 140 |
| `rounded_corner_radius` | 115 px | |

So Lomiri's 84 px is 60 % of Android's 140 px. In `OP5D2BL1.yaml`: `CollapsedPanelHeight: 140`;
collapsed cutouts `0 0 32 140` (the left corner: r - sqrt(r^2 - (r - h/4)^2) = 32 for r 115, h 140),
`591 0 82 140` (the camera with 6 px either side, stone's tighter cutout, after a wider one let a wider
indicator jump left of it), `1240 0 24 140` (the right corner narrower, only the clock there); expanded
the same at 196 px (7 grid units), both corners 32 px.

Live (the yaml bound from a tmpfs over `/etc/deviceinfo/devices/OP5D2BL1.yaml`, `lomiri-full-greeter`
restarted): `device-info get` returns the three keys, and Lomiri loads `Panel/WithCutouts`. Its log
says `Panel/WithCutouts/LomiriPanel/graphics/rectangular_dropshadow.sci` cannot be opened: the panel's
QML asks for it next to itself, the package has it only in `Panel/graphics/` (Lomiri's own packaging,
the same on stone; only the menus' drop shadow).

The maintainer: 140 px looks a bit too tall; 128 px. So `CollapsedPanelHeight: 128` and the collapsed
cutouts at 128 px: `0 0 35 128` (the left corner by the same estimate, wider as the icons sit closer to
the curve), `591 0 82 128` (the camera ends at 111 px), `1240 0 24 128`; the expanded ones unchanged.

Image: `ubuntu.img` `4dff2b29...`, `userdata-ut.img` `d4a552c6...` (the yaml checked inside it).

### 5. Mir and idle vsync (open from stage 4, item 13)

Mir keeps HWC vsync on whenever the display is on; Android's SurfaceFlinger turns it off when
nothing draws. With `vblankoffdelay=0` the cost is now one interrupt per frame (0.8 % of a core), so
this is low priority; it would matter for idle battery with the screen on. A Mir change, made with
item 2's rebuild if at all.

## Part B: performance

### 6. GPU governor

Goal: the GPU clocks up when Lomiri or a game needs it and back down when idle, within the
vendor's frequency table.

What is known: on stone, `msm-adreno-tz` saw about 60 % busy for serialized frames and stayed low;
`mod_percent=200` let it ramp. The Adreno 750's table goes to 903 MHz.

Planned steps: measure under item 2's scrolling and item 14's game; change only the governor's
own tunables, never the frequency table.

### Item 6: the governor in a game (2026-11-30, UTDeck's port item P3)

UTDeck's port item P3 reads two observations as `msm-adreno-tz` holding a GPU-bound game back: item 23's
run (310 to 422 MHz at 73 to 83 % busy, all levels allowed) and UTDeck's stages 6.3 to 6.5 (310 to 578 of
903 MHz at 80 to 93 % busy). It asks for the governor's own tunables, as stone's `mod_percent`.

**What there is to tune.** `msm-adreno-tz` is the only GPU governor in this kernel. Its tunable is
`devfreq/mod_percent` (the vendor's 100): the governor scales the busy time it sees by it, so at 200 a GPU
50 % busy looks full. Next to it, `dcvs_tuning_mingap`, `dcvs_tuning_numbusy` and `dcvs_tuning_penalty`
(all 0) are, by their names, tunables of the GMU's own clock scaling (the GMU is the GPU's management
microcontroller). Nothing documents them, so they stay at 0.

**A synthetic load** (`tools/phone-debug/gpu-load.qml` with `gpu-governor-test.sh`, the maintainer's OK,
the screen on): a full-screen shader through the vendor's GL driver, whose loop count sets the GPU's work
per frame. `mod_percent` was put back to 100 after each run.

| Shader loop | `mod_percent` 100 | higher |
| --- | --- | --- |
| 48 (120 fps either way) | 460 to 514 MHz, 61 to 64 % busy | 300: 903 MHz 85 % of the time, 34 to 36 % busy |
| 256 (held by the GPU) | 90 fps, 903 MHz 81 % of the time | 150, 200, 300: 82 to 83 fps each, the phone warming (skin up to 48 °C) |
| 384 | 56 fps at 839 to 903 MHz | |

So this kernel honours `mod_percent`, and at 100 a steady GPU-bound load already climbs to the top step.
A higher value only raises the clock where the panel caps the frame rate, which spends power for nothing.

**Stray, A/B** (`tools/phone-debug/gpu-governor-ab.py`, the maintainer's OK): Stray at 720p through UTDeck
and Turnip, standing still, the phone charging. No `Performance1` hold, so level 1's rules applied.
Windows of 20 s, with `mod_percent` put back to 100 after:

| `mod_percent` | fps | GPU MHz (allowed) | GPU busy | X4 busy | skin °C |
| --- | --- | --- | --- | --- | --- |
| 100 | 35.4 | 700 (629 to 770) | 87 % | 87 % | 55.6 to 56.2 |
| 200 | 32.2 | 466 (366 to 578) | 94 % | 80 % | 56.3 to 57.8 |
| 100 | 15.9 | 270 (231 to 310) | 95 % | 78 % | 54.6 to 56.2 |
| 200 | 21.1 | 366 (310 to 422) | 95 % | 73 % | 54.6 to 55.3 |
| 100 | 19.7 | 332 (231 to 422) | 96 % | 71 % | 54.6 to 55.5 |
| 200 | 16.9 | 288 (231 to 366) | 96 % | 68 % | 55.0 to 55.8 |

The skin was at 54.6 °C when the run began, so stage 1 (55 °C, item 23) moved the GPU's allowed maximum
throughout. The frame rate followed that maximum, not `mod_percent`. Right after the run, at 100, the GPU
was at its allowed maximum in all 80 samples (every 0.25 s for 20 s, 97 % busy). That maximum was 231
MHz, the lowest step, with the GPU's cooling device at state 11.

**The same game from its start**, from UTDeck's `.sensors` log (every 2 s) and `.frames` log:

- At launch the skin was 39 °C. In the game, the GPU ran at 903 of 903 MHz at 77 % and 89 % busy
  (08:39:44 and 08:39:57), with the skin at 49 then 54 °C.
- From 55 °C, the GPU's maximum fell one step every 5 s (the rule's sampling): 903 to 231 MHz in about a
  minute (08:39:57 to 08:40:58). It then stayed between 231 and 366 MHz while the skin sat at 55 to 56 °C,
  because stage 1 steps back up only below 53 °C.
- The A520s and A720s were stepped down the same way (at 08:43: 364 and 1190 MHz).
- The frame rate: 75 fps at 36 s, 41 at 56 s, 31 at 87 s, and 14 to 21 fps from 107 s on.

**Where that leaves item 6.** In Stray the governor took the GPU to the top step on a cool phone, and to
whatever the rules allowed after. What held the game at 14 fps was stage 1 at level 1, and `mod_percent`
cannot move a clock past that. Charging adds its own heat, so an unplugged phone gets further before 55 °C.
This run does not explain item 23's low clocks (310 to 422 MHz at 73 to 83 % busy, nothing throttled).
Whether `mod_percent` helps there would need the same A/B on a cool phone, before 55 °C. The maintainer
skipped it: under the current rules the GPU holds 903 MHz for only a few seconds, too short to measure.
Item 6 is closed with no change: `mod_percent` stays at the vendor's 100.

### 7. Thermal profiles

Goal: the vendor's thermal profiles readable and selectable from the Ubuntu side, as UTDeck uses
the Nothing Phone (1)'s `high.perf` (+16 % in Stray at the same temperature). Moved here from stage
4, item 10.

Planned steps:
1. Read-only: `thermal-engine-v2`'s configuration and profiles, how Android selects one (a
   property, the thermal HAL, OnePlus's performance service), and which zones cover the CPU
   clusters, the GPU, the NSP (the NPU) and the skin.
2. A small selector (a script or `giuliac-thermal`), with only the vendor's own profiles.
3. UTDeck's sampler and boost read this phone's cluster names and sensors (item 12).

### 23. Thermal throttling: the phone gets far too hot (2026-11-28, the maintainer)

Goal: the phone throttles on its surface temperature as OnePlus made it to, so it never gets as hot as
it does now. The maintainer: in Stray the phone does not seem to throttle at all, and it really should
not get that hot; the port's issue, not UTDeck's. Seen (item 12's session): the CPU sensors 79 to 94 °C,
the GPU 86 °C, `skin-msm-therm` 63 then 69 °C, the battery 49 °C, with only one cooling step (cpu7) ever
active.

What throttles on this phone, read-only (2026-11-28):

- **The kernel's own trips are last-resort limits.** The CPU zones (for example `cpu-1-2-0`) pause cores
  at 108 and 110 °C (`thermal-pause-*`, `cpu-hotplug*`); `gpuss-0` lowers the GPU at 95 °C; `xo-therm`
  takes cores offline at 78 and 80 °C. `skin-msm-therm` showed trips at 50 and 60 °C, but its only bound
  cooling device is `gpu-dump-skip-cdev` (a debugging aid, not a limit); neither is a throttling
  threshold (see "The skin sensor's trips" below).
- **Qualcomm's `thermal-engine-v2` runs with no device policy.** `/vendor/etc/thermal-engine.conf` is
  empty ("File empty by default"), so it uses its built-in configuration (`thermal-engine-v2 -o`, 944
  lines): shutdown rules at 115 °C (`VIRTUAL-*-TJ-SHUTDOWN`), `CHARGE-SKIN-MONITOR` (charging reduced
  above 51 °C on `skin-msm-therm`), and copies of the kernel's zones. Nothing throttles the CPU or GPU on
  the surface temperature.
- **OnePlus's own throttling is the missing piece.** The vendor has it ready: `horae_shell_temp.ko`
  takes the phone's estimated surface temperatures through `/proc/shell-temp` (world-writable, "ID
  TEMPERATURE", for `SHELL_FRONT`, `SHELL_FRAME`, `SHELL_BACK`) and makes them the thermal zones
  `shell_front`, `shell_frame`, `shell_back`; `oplus_ipa_thermal.ko` (which depends on it) runs the
  kernel's power budget governor (IPA, `power_allocator`: it shares a power budget among the CPU and GPU
  to hold a target temperature) on them. Here the three zones are disabled and read 0 °C, and their
  budget files (`sustainable_power`, `k_po`, `k_pu`, `k_i`, `k_d`) answer with I/O errors: nothing has
  configured or fed them. On ColorOS that is OnePlus's daemon `horae`, with its encrypted configuration
  (`/odm/etc/horae/horae_target.conf`, present here, and per-SoC files on the system side).
- **Why it is missing: the port's system image.** horae is a system-side program
  (`/system_ext/bin/horae`, `/system_ext/etc/horae/*.conf`, `/system_ext/etc/init/horae.rc`, started when
  `persist.sys.horae.enable` is 1). This port's Android system image is Halium's generic one
  (`lineage_halium_arm64-userdebug`), not crDroid's, so it lacks it; crDroid 12.12's own `system_ext`
  (from the release's `payload.bin`) has all of it (`bin/horae`, `horae.conf`, `horae_SM8650.conf` and
  three other SoCs' files, `horae.rc`, and `persist.sys.horae.enable=1` in its `build.prop`). LineageOS
  ships the same for the OnePlus 12 family (`sm8650-common`: horae, its configurations, `horae.rc`,
  `persist.sys.horae.enable=1`).

What horae needs, checked against this port's system image: most of its libraries are there; six come
from crDroid's `system_ext` (`vendor.oplus.hardware.performance-V1-ndk`, `charger-V1-ndk`,
`displaypanelfeature@1.0` and `-V1-ndk`, `libostatslog`, `libprotobuf-cpp-lite-21.7`), one from crDroid's
system (`android.hardware.health-V1-ndk`), and `libostatslog` needs statsd's `libstatspull` and
`libstatssocket` (Android's statsd APEX).

The rest of its needs are on the phone: statsd's APEX (`libstatspull`, `libstatssocket`), the health
HAL, OnePlus's charger, display panel and performance services, `/odm/etc/horae/horae_target.conf`,
`/proc/oplusVersion`.

**Live test** (2026-11-28, the maintainer's OK; Stray running): horae, its 7 libraries, its 5
configurations and `horae.rc` from crDroid 12.12's images in a tmpfs (`/run/giuliac-horae`), merged with
overlay mounts over `/android/system/system_ext/{bin,lib64,etc}` (the container's `rootfs/system` is in
the same shared mount group, so it saw them); started by hand in the container. First run: "horae is not
enabled"; with `persist.sys.horae.enable` set to 1 (as crDroid's `build.prop` has it; a persistent
property, kept in the container's data) it runs: "starting horae version:a6cec4d", "platform (SM8650)",
"load normal fitting model", every 5 s "target_temp:38800, back:38800, frame:38800, front:38800 ...
algo:0", rising to 40.0 °C in 3 minutes of play; `/proc/shell-temp` and the three `shell_*` zones follow
(still disabled). Missing for it: "unable to get ThermalService" (Android's framework, not run on
Halium), "BATTERY_ID mismatch! use default", no ambient, `temp_level_config` or heat source models.

**horae only estimates; nothing acts on it.** Every 5 s it logs "Entering notifyCallback, binder clients
size 0": it sends its results ("broadcast thermal level:%d, temp:%d", "Broadcast throttling %d: %d") to
clients registered with its binder service (`horae`), and none is. On ColorOS that is OnePlus's
framework. No vendor binary or library refers to horae, and nothing in crDroid's `system` or
`system_ext` does either (their native files and the code in every APK and JAR searched): on crDroid,
and LineageOS (whose `thermal-engine.conf` for the OnePlus 12 family is empty too), horae runs with no
client as here. So with horae the shell zones get a real temperature, which OnePlus's kernel parts and
daemons read (the touch daemon logs "shellback temperature updated"), but no CPU or GPU limit follows.

During the test (12 samples, 2 minutes): 23.6 to 35.1 fps, CPU 65 to 76 °C, GPU 61 to 63 °C, skin 51 °C,
battery 39 °C, no cooling device active (this session ran cooler than item 12's). The GPU at 310 to 422
MHz while 73 to 83 % busy is not thermal: all 12 of its power levels are allowed (`max_pwrlevel` 0,
`thermal_pwrlevel` 0, `devfreq` 231 to 903 MHz), so that is `msm-adreno-tz`'s own choice.

What can throttle here: `thermal-engine-v2` takes rules from `/vendor/etc/thermal-engine.conf` (empty on
this phone and on LineageOS), with the cooling devices by name (`cpufreq-cpu0` to `cpu7`, the GPU's
`devfreq-3d00000.qcom,kgsl-3d0`, `thermal-pause-*`, `cpu-hotplug*`); of its 100 copies of the kernel's
zones, only `cpu-1-2-1` limits a clock below near-shutdown temperatures (`cpufreq-cpu7` at 90 °C: the
one cooling step seen in item 12).

**The skin sensor's trips** (corrected the same day; the maintainer had chosen "the skin sensor at the
vendor's 50/60 °C" on my wrong description): the vendor's device tree gives `skin-msm-therm` three trips,
`active-config0` and `active-config1` at 125 °C and `skin-msm-config0` at 60 °C with 10 °C of hysteresis,
the last bound to `gpu_dump_skip` (a debugging aid that skips GPU snapshots when hot). The "50 °C" read
before is the second 125 °C trip reprogrammed at runtime: it read 50, then 48 °C (thermal-engine's own
rule for it: set 49 °C, clear 3 °C), most likely thermal-engine moving it to be woken near its charging
monitor's 51 °C. So the vendor has no throttling threshold on the skin sensor; the 60 °C trip is the
only device tree value there.

Planned steps:
1. Done above: horae's needs, and what it does without the Android framework (estimates only).
2. Done above: the live test.
3. To decide with the maintainer: the controller that acts on the temperature (a `thermal-engine.conf`
   with rules on horae's shell temperature or on `skin-msm-therm`, limiting the CPU clusters and the GPU
   through the vendor's own cooling devices), its sensor and its temperatures (OnePlus's are in
   horae's encrypted files; the vendor's device tree has no throttling trip on `skin-msm-therm`, only 60
   °C for the GPU dump skip).
4. In the image: horae and its files through the Halium overlay (`system/system_ext`, as `odm/lib64`
   already is), started as on crDroid, and the controller; NOTICE (OnePlus's binaries, from crDroid's
   build).

**The controller** (2026-11-28, the maintainer: the skin sensor, 55 and 62 °C). `thermal-engine-v2`'s
own control loop (`algo_type ss`: above the set point it steps the device's maximum down one level every
sample, below the clear point back up, in between it holds), one rule per device, so the kernel's skin
zone (whose trips the engine's charging monitor and the GPU dump skip use) stays as it is:

| Stage | Set point | Released below | Devices (thermal-engine's names) |
| --- | --- | --- | --- |
| 1 | 55 °C | 52 °C | `cpu-cluster3` (cpu7, X4), `cpu-cluster2` (cpu5-6), `cpu-cluster1` (cpu2-4), `gpu` |
| 2 | 62 °C | 59 °C | the same, and `cpu-cluster0` (cpu0-1, A520) |

What the engine accepts was found by trying (its format is not published): the kernel's cooling device
names (`cpufreq-cpu7`, `devfreq-...kgsl-3d0`) and `cpu7`, `gpu0` give "Error with field 'device'";
`cpu-cluster3` and `gpu` parse. The engine numbers clusters as the kernel's topology does (`cluster_id` 0
to 3). Checked live with a set point below the skin's temperature (35 °C for `cpu-cluster3` and `gpu`,
sampled every second): policy7's maximum fell 3302, 3187, 2995, 2803, 2630, 2380 MHz in 15 s and the
GPU's 903, 770, 629, 422, 231 MHz, the other clusters untouched. Removing the rule and restarting the
engine gave the GPU back but left policy7 at 2380 MHz (the `cpu-cluster3` cooling device at state 15 of
34; set back to 0 by hand): the engine does not release a device it stops controlling, so the rules stay
loaded from boot on. Then the real rules, live (a tmpfs file bound over `/vendor/etc/thermal-engine.conf`,
the engine restarted): all 9 sections in its active settings, no parse errors.

In the repository: `overlay/system/usr/share/halium-overlay/vendor/etc/thermal-engine.conf` (bound over
the vendor's empty file, before the container starts). horae: `tools/extract-crdroid-horae.sh` takes its
14 files from crDroid 12.12's release zip (`payload.bin`: `system_ext` and `system`, through
`payload_dumper` and `debugfs`), checks each against its SHA-256 and keeps them in `out/crdroid-horae/`
(31 s the first time, then cached); `tools/build-rootfs.sh` puts them in the Halium overlay under
`android/system/system_ext/{bin,lib64,etc}` (each with `.halium-overlay-dir`, merged as in the live test),
and `.../system_ext/etc/init/giuliac-horae.rc` sets `persist.sys.horae.enable` 1 at boot complete, as
crDroid's `build.prop` does. Nothing of OnePlus's is in the repository. Why horae although it does not
throttle: OnePlus's charger, touch daemon and kernel read its surface temperature, which without it
reads 0 °C (the charger would see a cold phone; item 12's hot session was while charging, the battery
at 49 °C).

**After the image** (2026-11-28, `a94eb750...`): horae started by itself (`persist.sys.horae.enable` 1,
`/proc/shell-temp` 38.6 °C), thermal-engine with the 9 rules, `Boost1` activatable; Stray (app 0.3.59)
boosted through it ("6 of them through io.github.alphaliu01.utdeck.Boost1", the rest inheriting). The
maintainer: the boost works, but the throttling nerfs the CPU, the X4 most, while for UTDeck one core's
speed matters most (games run translated, the GPU more or less natively). In the run (UTDeck's sampler
every 2 s, the engine's log; 6 minutes):

| | Start | Within 40 s on |
| --- | --- | --- |
| Frame rate | 58.5 fps | 25 to 44, then a flat 30.0 for the last 3 minutes |
| X4 (cpu7) maximum | 3302 MHz | 1708 to 2553 MHz (load 84 to 99 %) |
| A720s (cpu2-4, cpu5-6) maximum | 3148, 2956 MHz | 1401 to 2380, 1075 to 2246 MHz |
| GPU maximum | 903 MHz | often 231 to 500 MHz |

- It started about 40 s after the game did: `skin-msm-therm` sits on the board near the chip and rises
  with the chip's power within seconds (horae's surface estimate stays about 11 °C below it).
- It swings: each `ss` rule steps its device one level every 2 s regardless of the others; the GPU went
  from level 9 to 1 in 16 s and back to 10 in the next 16, the CPU clusters likewise (195 actions in 6
  minutes).
- Every device is stepped alike, so the X4, flat out with the boost, loses as much as the GPU.

Where the fix belongs: the policy is the port's (the vendor gives none), so the order in which devices
give way is fixed here; which order suits the program in front (a translated game: keep the X4, give way
with the GPU and the A720s first) is UTDeck's to say, through a profile it asks for, as with item 17's
cap and item 7's plan for thermal profiles.

**The X4 last** (2026-11-28, the maintainer's choice of the fix here; a profile UTDeck could ask for is
left until a program wants another order). New rules:

| Stage | Set point | Released below | Devices |
| --- | --- | --- | --- |
| 1 | 55 °C | 53 °C | `gpu`, `cpu-cluster1` and `cpu-cluster2` (A720), `cpu-cluster0` (A520) |
| 2 | 62 °C | 59 °C | `cpu-cluster3` (X4), `device_perf_floor 2496000`: never below 2.5 GHz |

Sampling every 5 s instead of 2 (a slower step, less overshoot past the clear point), released 2 °C below
the set point instead of 3. Above this the vendor's own limits still apply to the X4 (`cpufreq-cpu7` at
90 °C on `cpu-1-2-1`, pauses at 108 and 110 °C). The floor's unit was checked live (a probe rule on
`cpu-cluster3` below the skin's temperature: policy7's maximum 3187, 2995, 2803, 2630, then 2496 MHz and
held, while the engine's level kept rising; released by hand after). The 5 rules live: all in the
engine's active settings, no parse errors.

Image: `ubuntu.img` `5fee09dd...`, `userdata-ut.img` `6431ba78...` (the new rules checked inside it).


### 8. Boost on touch and app start

Goal: the short clock floors Android gets from the perf HAL on a touch or an app start, for
Lomiri's first frames.

Planned steps: read how the perf HAL is called (`vendor.qti.hardware.perf2`, its hint IDs), then a
small client on the Ubuntu side, the same way stage 4 talks to other vendor services; measure
item 1's numbers with and without it.

## Part C: UTDeck and dolphin-ut on this phone

From [stage6-new-phone.md](stage6-new-phone.md), sections 2, 3, 6 and 7, in that file's order of
work. UTDeck's code lives in its own repository; this port carries what the phone needs (kernel,
udev rules, overlay files, vendor services).

### 9. UTDeck's stage 0 probe

Goal: UTDeck's read-only probe on this port (kernel features, KGSL, device access, memory), the
same checks it ran on stone and the Nothing Phone (1).

Planned steps: run it; record what differs from the other two phones; anything missing becomes an
item here (most of section 6's list is already known, see "Where it stands").

Implementation notes (2026-11-27): UTDeck's stage 0 was a set of checks, not one script. Its
section 1 checks are now `tools/phone-debug/utdeck-stage0.py` (read-only, as phablet: the kernel
configuration, system calls called directly through ctypes, sysctls, device nodes, CPUs, memory);
its section 2 is UTDeck's own `wlegl-probe.py`, run from a scratch copy that also asks for this
panel's sizes (1264x2780 and 2780x1264). Its sections 4 and 5 (Turnip, DXVK's features,
Geekbench) belong to items 10 and 14.

Results (2026-11-27), against stone's (UTDeck `stage0-probe.md`):

| # | Question | giuliac | stone | What it changes |
| --- | --- | --- | --- | --- |
| 1a | 4 KiB pages | yes | yes | |
| 1b | Address space | 39 bits | 39 bits | the same: Wine 11.15 or later, or `-static-pie` (UTDeck's bases are both fine) |
| 1c | Fast synchronization | **fsync possible** (`futex_waitv` present), esync possible, no NTSync | esync only | Proton's Wine can use fsync here; NTSync is item 21 |
| 1d | `userfaultfd` | **present**: plain call EPERM (`vm.unprivileged_userfaultfd` 0), but **`UFFD_USER_MODE_ONLY` works** as phablet | missing | Proton's fast write-watch path is open |
| 1e | User namespaces | yes (`unshare -Ur` gives uid 0) | yes | pressure-vessel possible |
| 1f | `/dev/uinput` | **rw for phablet** (root:plugdev 0660) | no access | touch controls can become a virtual gamepad |
| 1f' | `/dev/uhid` | root:root 0660, no access | root:3011 | only needed for HID-level virtual devices |
| 1g | `/dev/input/event*` | rw (android_input) | readable | |
| 1g' | `hidraw` | `CONFIG_HIDRAW` y, no node now (no pad); HID drivers for Sony, PlayStation, Nintendo, Steam, Microsoft built in | the same | permissions to check with a pad connected (item 12) |
| 1h | GPU device | `/dev/kgsl-3d0` 0666; `card0` and `renderD128` are the display controller's | the same | Turnip can open KGSL from any app |
| 1i | CPU | 2x Cortex-A520 (cpu 0-1), 5x Cortex-A720 (cpu 2-6), 1x Cortex-X4 (cpu 7); **LSE2 (`uscat`) and RCPC2 (`ilrcpc`)**, i8mm, bf16 | A55 and A78, no LSE2 or RCPC2 | FEX gets the instructions that make x86 memory ordering cheaper |
| 1j | Core parking | `core_ctl` **on for cpu 5-6 and cpu 7, minimum 0: the three fastest cores parked at idle**; off for cpu 0-1 and 2-4; `nproc` 8 | on for the little cluster, `nproc` 6 | thread pools see all 8 here, but a game may start on 5 active cores; items 6 and 8 (it may also be why System Settings scrolled at 42 fps, item 1) |
| 1k | Kernel | `PREEMPT`, HZ 250, `UCLAMP_TASK` and `UCLAMP_TASK_GROUP` y, **transparent huge pages `always`**, PSI y, `memory.reclaim` in phablet's cgroup | THP not set; `/proc/<pid>/reclaim` | small gains for FEX and big games; UTDeck's stage 5.3 reclaim can use the cgroup file |
| 1l | Memory | 11.5 GB, 8.8 GB available at idle; zram 6 GiB; swappiness 100; `overcommit_memory` 1; `mmap_min_addr` 32768 | 7.3 GB, zram 2 GB | |
| 1m | Others | `memfd_secret` missing; `clone3`, `pidfd_open`, `process_madvise`, `close_range`, `openat2`, `epoll_pwait2`, `io_uring` present; `binfmt_misc` built in, not mounted; open files 1024 soft, 1048576 hard | `close_range`, `openat2`, `epoll_pwait2` missing | |
| 1n | NPU | `/dev/adsprpc-smd` 0664 system: **read-only for phablet** | | item 22 |
| 2 | `android_wlegl` buffers | **pass**: version 2, no `zwp_linux_dmabuf_v1`; every size gives a linear buffer, stride rounded up to 64 px (1264 to 1280, 2780 to 2816), from the `qcom,system` heap, 2 fds (the second 32 KiB of metadata), mmap and `DMA_BUF_IOCTL_SYNC` work | pass, 22 ints | the handle has **26 ints** here (22 on stone); RGBA buffers are padded to a height rounded up to 32 rows (2784 for 2780, 736 for 720), still linear. UTDeck's patch reads fd[0] and the stride only: item 10 confirms it |

The load average at idle is about 3.5, from three vendor kernel threads that sleep in the
uninterruptible state (`usbtemp_kthread`, `ufcs_sm`, `smcinvoke_adci_thread`): counted in the load,
no CPU used.

Item 9 done: nothing in it stops UTDeck; the core parking goes to items 6 and 8, the pad's `hidraw`
permissions to item 12, the NPU node to item 22.

### 10. Turnip on the Adreno 750

Goal: Vulkan 1.3 through Turnip's KGSL backend on this GPU, presenting to Lomiri through
`android_wlegl`.

What is known: UTDeck's Turnip patches were only tested on Adreno 6xx (a6xx); the Adreno 750 is a7xx,
which upstream Turnip supports, but not yet with UTDeck's presentation path. Buffers shared with
Lomiri must be linear: a UBWC buffer would be read wrongly (stone's stage 0 checked this for its
Lomiri, stage6-new-phone.md section 2).

Planned steps:
1. `vulkaninfo` and Mesa's own tests (`deqp-vk` subsets) on KGSL, headless.
2. A Vulkan program presenting through `android_wlegl`: correct colours, no tearing, the buffer's
   layout checked (linear).
3. zink on Turnip for OpenGL, through Mesa's EGL (UTDeck's patch 0003), on Lomiri.
4. DXVK's own test (UTDeck's Direct3D 11 test program).

Implementation notes (2026-11-27): the driver is UTDeck's own build, `UTDeck/build/turnip`
(`tools/mesa-build/build-turnip.sh`: panxiao81/debian-mesa `adb4b85e82`, Mesa 26.2.5 with the
`android_wlegl` WSI patch, plus UTDeck's patches 0001 to 0006; library sha256 `664e9a88...`),
unchanged. As in UTDeck's stage 0, the phone has no standard Vulkan loader and no `vulkaninfo`
(only libhybris' `libvulkan.so.1.2.183`), so Ubuntu 24.04's arm64 `libvulkan1` and `vulkan-tools`
1.3.275 were unpacked on the PC and put in the test folder (`/home/phablet/utdeck-probe/vk/`); the
driver is chosen with `VK_DRIVER_FILES` and its ICD file, the loader with `LD_LIBRARY_PATH`.
Nothing system-wide changes.

Step 1 (2026-11-27), as phablet over adb:
- `vulkaninfo`: one device, **"Turnip Adreno (TM) 750"**, API **1.4.354**, driver Mesa 26.2.5
  (`git-adb4b85e82`), conformance 1.4.0.0, 185 device extensions. No driver errors.
- Presentable surface on Lomiri (`VK_KHR_wayland_surface`): 4 formats, all RGBA (R8G8B8A8 SRGB
  and UNORM, UTDeck's patch 0005); present modes MAILBOX and FIFO; `minImageCount` 4.
- DXVK 2.7.1's required features (`UTDeck/tools/ut-probe/dxvk-check.py` against DXVK's
  `dxvk_device_info.cpp`): **41 of 41**, Vulkan 1.3 and 256-byte push constants: ok.
- Beyond 2.7.1: `storageBuffer16BitAccess` and `storageBuffer8BitAccess` **present** (missing on
  stone's Adreno 619, where they kept DXVK at 2.7.x), so DXVK 3 is possible here;
  `descriptorBuffer` and `nullDescriptor` present (VKD3D-Proton); `shaderFloat64` absent (DXVK
  does not need it).
- Full dumps in the phone's test folder (`turnip750-vulkaninfo.txt`, the JSON `VP_VULKANINFO_...`),
  not committed. Mesa's `deqp-vk` subsets are left for a later look, if a game shows a driver bug.

Step 2 (2026-11-27): `vkcube-wayland --c 1200 --present_mode 2` (FIFO) on Turnip, presenting
through `android_wlegl`, with `fps-panel.py` beside it (the screen on, the phone on the charger):
- 1,200 frames in 10.40 s; the panel committed **119.2 to 119.8 frames a second** for the whole run
  (the first and last seconds partial); GPU 231 MHz, 57 % busy.
- **0.73 s of CPU in all, about 0.6 ms per frame** (7 % of one core), against 25 ms per frame for
  stone's software presentation before the patch: the frames go to Lomiri without CPU copies.
- The maintainer: colours and the logo right, smooth, no tearing. So the 26-int buffer handle
  (item 9) is read correctly, and the buffers are linear.

Step 3 (2026-11-27): zink on Turnip, through Mesa's EGL (UTDeck's build `UTDeck/build/zink`, the
same Mesa with patches 0001 to 0005), set up in `/home/phablet/utdeck-probe/zink/` as UTDeck's stage
1.3 did (`lib/`, a glvnd vendor file, an ICD file, `env.sh`); the one difference here:
`LD_LIBRARY_PATH` also puts our Vulkan loader before libhybris' `libvulkan.so.1`. Test program:
UTDeck's `gltest`.
- Headless: OpenGL **4.6 core** and OpenGL ES **3.2**, renderer "zink Vulkan 1.4 (Turnip Adreno (TM)
  750)"; the triangle 0 pixels wrong, the compute shader 0 values wrong, no GL errors, in both.
- On screen (the window 1264x2708, below the indicator panel), 1,200 frames each; the maintainer:
  all three looked the same, right and smooth:

| Run | Frame rate (median frame time) | Frames per band (6-10.5 / 10.5-14 / 14-20 ms) | Committed per second | CPU per frame |
| --- | --- | --- | --- | --- |
| zink, OpenGL 4.6, swap interval 1 | 74.7 fps (13.15 ms) | 1 / 884 / 282 | about 76 | 1.61 ms |
| zink, OpenGL ES, interval 1 | 74.1 fps (13.23 ms) | 0 / 842 / 325 | about 77 | 1.65 ms |
| vendor Adreno GLES through libhybris, interval 1 | 117.5 fps (8.31 ms) | 1,163 / 5 / 0 | 120 | 0.89 ms |

- So zink waits about 5 ms more per frame than the vendor driver when it waits for vsync: UTDeck's
  stage 1.4 found why (Mesa's EGL for zink, `dri2_wl_kopper_swap_buffers_with_damage`, waits for
  its frame callback before it sends the frame's GPU work). On this phone Lomiri itself answers in
  time (the vendor driver and native Turnip reach 120), so that wait is zink's own.
- UTDeck's game defaults (no vsync wait, `vblank_mode=0` / interval 0, and a frame limiter), zink
  GLES, 600 frames each:

| Run | Frame rate (median) | Frames per band (<6 / 6-10.5 / 10.5-14 / 14-20 ms) | Committed per second | stone (UTDeck stage 1.4, M3) |
| --- | --- | --- | --- | --- |
| interval 1, `--flush` | 80.6 fps (12.20 ms) | 0 / 5 / 516 / 46 | 80.2 to 81.5 | 51 to 55 |
| interval 0, limiter 60 | 60.0 fps (16.63 ms) | 0 / 0 / 7 / 562 | **59.5 to 59.7** | 59.6 to 59.9, less even |
| interval 0, limiter 90 | 90.0 fps (11.27 ms) | 0 / 202 / 356 / 11 | **89.4 to 89.7** | 86 to 89.5 |
| interval 0, limiter 120 | 120.0 fps (8.32 ms) | 17 / 525 / 27 / 0 | **115.5 to 119.9** | 101 to 107 |

  UTDeck's defaults hold here and work better than on stone: steady 60 and 90, and 120 nearly
  reached. 120 becomes a real target for light games on this phone.

Step 4 (DXVK's Direct3D 11 test) needs UTDeck's Wine runtime: it moves to item 13.

Item 10 done (steps 1 to 3): Turnip on the Adreno 750 creates a device with DXVK's features, presents
through `android_wlegl` at 120 Hz without CPU copies, and zink gives OpenGL 4.6 and ES 3.2 on it.

### 11. Lomiri's Wayland protocols, touch and input

Goal: Wine's Wayland driver works as UTDeck's patches expect.

Planned steps: check the protocols Lomiri offers here against UTDeck's patches (no `wp_viewporter`,
no relative pointer, no pointer locking, no text input on Mir 1: the same as stone, or better);
touch through `wl_touch` (Wine's first finger as the mouse, patches 0002 and 0025); a mouse's side
buttons (lost inside Lomiri on the Nothing Phone (1) although the kernel sees `BTN_SIDE` and
`BTN_EXTRA`).

### Item 11: Lomiri with Wine's windows, qtmir's textures (2026-11-30, from stone-ut)

Reported from UTDeck's stage 6 (its item S1) on stone and on this phone:
- After about 20 minutes of a Wine game, the screen flashes to Lomiri's wallpaper whenever something
  moves. The flashing spreads to every window, the shell's icons draw corrupted, and Lomiri dies.
- Lomiri's memory grows by about 1.7 MB a minute while a Wine game runs. Lomiri also died outright,
  without the flashing.

Found and fixed on stone first (`stone-ut/docs/roadmap-release.md`, item 20, commit `26564e65`). Both
bugs are in qtmir, the Qt layer Lomiri draws client windows through (`MirGlBufferTexture`, the wrapper
for a client's buffer). A **texture** is a GL image with a numeric name. **Binding** one makes it the
one GL draws with, and **deleting** one frees its name for the next texture made.
1. qtmir deleted textures that belong to Mir. Mir binds the same name again for the buffer's next
   frame, so a window drew nothing (the wallpaper showed) or, once the name was reused, one of the
   shell's own textures (its icons, a framebuffer's image), which the next deletion freed in turn.
2. qtmir bound the previous frame's texture again after reading a buffer's name. Mir's Wayland thread
   had deleted that texture a few milliseconds earlier, so the bind made a new, empty texture that
   nobody ever freed: about 33 a second with a Wine game, the driver objects piling up in Lomiri. It
   also left the GPU driver's table inconsistent, which crashed Lomiri inside the driver.

**The same here.** This phone runs the same package, `qml-module-qtmir0.1`
0.7.2+0~20260902145802.6+ubports24.04.2~1.gbp418ba7, and its plugin is the same file as stone's (SHA256
`0bca91be…`, on the phone and in the root filesystem tarball). Read on the phone (2026-11-30, image
`23d2818b...`): this boot's Lomiri logged `MirGlBuffer::~MirGlBuffer: no context` at each game start
(the first sign on stone) and held 358 MB at 21:35 (started 17:28, with UTDeck's runs since).

**The fix, copied from stone with paths changed:**
- `tools/qtmir/`: stone's two patches unchanged, and its build (qtmir at the package's own commit
  `418ba723`, cross-built in Docker with Debian's flags). The build here gives the same file as
  stone's, SHA256 `9f37c44d…`.
- The plugin is in the overlay at the packaged path,
  `/usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application/libqtmirapplicationplugin.so`, as the
  other rebuilt libraries are here. stone bind-mounts it at boot instead, because stone's root is
  upgraded with dpkg; this phone's root filesystem is rebuilt and flashed.
- `tools/build-rootfs.sh` stops if the tarball's packaged plugin is not `0bca91be…`, so a newer qtmir
  is never mixed with this build. After a qtmir update the patches are rebuilt on the new commit.
- Test tools from stone: `tools/phone-debug/qtmir-texture-test.sh` (install the plugin into `/run` for
  a live test, and a status: which plugin Lomiri loaded, its warnings, GPU faults, Lomiri's memory),
  `gltrack/` (an `LD_PRELOAD` texture tracker for Lomiri), `core-backtrace.py` and `vtable-count.py`.
  stone counted the leaked driver objects by two offsets in its own Adreno driver. This phone's
  driver is a different build, so the status counts them only when its offsets are given.

stone's live result with both fixes (wiliwili, 26 minutes): no flashing, no crash, no GPU fault,
Lomiri's memory flat (315 to 318 MB). Not measured here yet.

Image `a57e3a86...` (2026-11-30): `23d2818b...` plus the patched plugin; the build's own check found
the packaged plugin `0bca91be…` in the tarball and the patched one in `ubuntu.img`. Installed and
booted the same day: the boot log as before (`console-setup` fails on the read-only root as on earlier
boots; ofono's "no battery detected" when it starts before UPower, as on boots -4 and -5). Every
`giuliac-*` service up, `/dev/ntsync` present, the vendor's caps. `qtmir-texture-test.sh status` (run
over ssh, nothing copied to the phone): the plugin on disk is `9f37c44d…` and the running Lomiri has
loaded it; no "no context", no "Framebuffer incomplete", no buffer type switch, no GPU fault; Lomiri
at 341 MB just after its start.

Next: a Wine game for 30 minutes or more through UTDeck: no flashing, no "no context" warning, and
Lomiri's memory flat (`qtmir-texture-test.sh status` before and after).

### Item 11: Mir's warning on every subsurface frame (2026-12-02, UTDeck's port item P12)

Found by UTDeck's stage 8.2 while reading the session's journal. During every Wine game since at least
2026-11-30, Lomiri logged this once per frame:

```
lomiri[...]: [...] < -warning- > mirserver: TODO: wl_subsurface.visiblity not implemented
```

That is 3600 lines a minute at 60 fps (counted per minute: 3596-3601), for the whole game, each one
formatted by Lomiri, then read, indexed, compressed and written to flash by journald. The journal was
530 MB.

**Cause.** Mir 1.8.3, the display server inside Lomiri (`libmir1server53`,
1.8.3-0ubports1+0~20260922183534.3+ubports24.04.2~1.gbp5e637d). `WlSurface::attach()` calls the
surface role's `visiblity()` on every buffer a client attaches, and the subsurface role's version
(`WlSubsurface::visiblity`, `src/server/frontend_wayland/wl_subcompositor.cpp`) did nothing but log
that warning. A **subsurface** is a surface placed inside a window; Wine's Wayland driver draws a
game's picture (Vulkan or GL) into one, so every frame was one attach on a subsurface. Upstream Mir
removed the function in 2.0 (`ee9c4bb`).

**What did not work without a rebuild:** Mir 1.8.3's logger prints every severity (no level option),
and systemd 255's `LogFilterPatterns=` is not applied to user units such as Lomiri's
(`lomiri-full-greeter.service`): tried with a transient user unit, the cgroup got the pattern
(`user.journald_log_filter_patterns`) and journald stored every line anyway.

**The fix:** `tools/mir1/`, one patch that removes only the subsurface's `log_warning` line (the
function stays, since `WindowWlSurfaceRole::visiblity()` still shows and hides windows). The build
uses the package's own source: upstream's `v1.8.3` tarball (UBports' `+dfsg` repack only drops CI and
test files; SHA256 checked) with UBports' `packaging/mir1` at `5e637dbb` applied
(`debian/patches/series`), cross-built in Docker with Debian's flags and `debian/rules`' configure
options (LTO on), only the `mir1server` target. Mir runs its own Wayland wrapper generator during
the build; the arm64 one cannot run on the PC, so UBports' amd64 build of the same version
(`libmir1wayland-bin`) is used.

Checked on the PC (2026-12-02):
- An unpatched build (`NOPATCH=1 REF=<the phone's library>`) has the same 481 exported symbols, the
  same needed libraries and soname as the packaged library, and its code section is the same size
  (1640696 bytes); its read-only data differs by 384 bytes (build paths).
- The patched build (`5a26e728…`, in the overlay at the packaged path) has the same exported symbols,
  needed libraries and soname. Function by function against the unpatched build, the only real
  change is `WlSubsurface::visiblity`, 20 bytes shorter; the rest is the linker's layout (its
  Cortex-A53 erratum 843419 stubs moved).
- The root filesystem tarball's packaged library is the phone's (`86fec110…`); `tools/build-rootfs.sh`
  stops if it is not, as it does for qtmir.

Live test before an image: `tools/phone-debug/mir1-warning-test.sh` (bind-mounts the build over the
packaged library until the next boot, restarts Lomiri, and counts the warnings since Lomiri's start).

**Live test (2026-12-02):**
- First try: Lomiri did not start ("libmir1server.so.53: failed to map segment from shared object",
  five times, then systemd gave up). The phablet session ended, every app closed, and LightDM logged
  phablet in again by itself once the bind mount was removed. The library was not the cause: `/run` is
  mounted `noexec` and a bind mount keeps its source's flags, so the kernel would not map the copy as
  code. The script now mounts a small tmpfs of its own (without `noexec`) for the copy, and `install`
  loads the library once with the loader (`ld-linux-aarch64.so.1 --list`) from the packaged path
  before anything restarts Lomiri; that check fails on `/run` with Lomiri's message and passes on the
  tmpfs. `qtmir-texture-test.sh` has the same weakness (a QML plugin is mapped as code too); it was
  only tested here through an image.
- Second try: Lomiri started on the patched library (`loaded: the file now on disk`), its start-up
  messages as usual. With Celeste through UTDeck on its title screen: 0 subsurface warnings since
  Lomiri's start, and Lomiri logged 0 lines in 20 s (before: 1200 in 20 s).

Image `a88f1c8f...` (2026-12-02): `a57e3a86...` (the qtmir fix) plus the overlay's
`libmir1server.so.53` (`5a26e728…`, the live-tested build: the copy bind-mounted on the phone has the
same checksum). The build's own checks found the packaged library `86fec110…` and plugin `0bca91be…`
in the tarball and the patched ones in `ubuntu.img`. Installed and booted the same day:
- the boot log as before: no error that the last three boots did not have, `console-setup` the only
  failed unit (the read-only root, as on earlier boots); every `giuliac-*` service up, `/dev/ntsync`
  present, the vendor's caps;
- the library at the packaged path is `5a26e728…` with no bind mount (the test's tmpfs is gone), and
  the running Lomiri has mapped that file (the same inode); no "failed to map segment";
- the qtmir plugin is still `9f37c44d…` and loaded; no qtmir warning and no GPU fault since the start.

Next: a game through UTDeck, to see no subsurface warning from the image's library.

### Item 11: P13, Lomiri aborts when a window that minimized itself is activated (2026-12-02)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P13). Aperture Desk Job (X11, through the
port's Xwayland) minimizes its window whenever it loses focus (SDL's "minimize on focus loss"), and
bringing it back from the app switcher aborted Lomiri, with the whole session:

```
ASSERT: "extraInfo->previousState != Mir::MinimizedState" in file ./src/platforms/mirserver/wrappedwindowmanagementpolicy.cpp, line 661
lomiri-full-greeter.service: Main process exited, code=killed, status=6/ABRT
```

**The cause, read in qtmir** (`src/platforms/mirserver/wrappedwindowmanagementpolicy.cpp`, the
installed package's commit `418ba723`). qtmir keeps, beside Mir's own state, a window's state and the
state to restore it to (`ExtraWindowInfo::state` and `previousState`). `activate()` restores a
minimized window to `previousState` and asserts that it is not "minimized". Two paths write them:
- `requestState()`, the shell's own changes: it saved the current state as the previous one even when
  the current state was "minimized". So restoring a minimized window made "minimized" the state to
  restore to next time.
- `advise_state_change()`, every change the shell did not ask for (a client minimizing its own window
  goes there: Mir's X11 window manager turns `WM_CHANGE_STATE` into a minimized window): it updated
  the state, never the previous one.

So the first return from a self-minimize stored "minimized" as the previous state, the game's next
self-minimize left both "minimized", and the next return hit the assert: exactly a game that minimizes
at every visit to the switcher. A window that minimized itself before the shell ever set a state would
have been restored to "unknown". Upstream qtmir's main branch has the same code.

**The fix: `qtmir-0003`.** Neither path records "minimized", "hidden" or "unknown" as the state to
restore to; `advise_state_change()` records the state a client's own change leaves; and `activate()`,
if there is still nothing to restore to, restores the window to the restored state with a warning line
("no state to restore the minimized window ... to") instead of the assert.

The policy is in qtmir's server library (`libqt5mir1server.so.1`, package `libqt5mir1server1`), not in
the QML plugin the port already built, so `tools/qtmir/build.sh` now builds both from the same tree and
ships the library in the overlay; `build-rootfs.sh` checks that the tarball's library is the packaged
`0091f7de...`. With `REF=` the build compares the library with the packaged one: an unpatched build and
the patched one both have its 1182 exported symbols, needed libraries and soname. The code section of
the unpatched build is 2.5 % smaller than the package's (320528 against 328736 bytes) with the same
options (Valgrind and LTTng found, `WITH_CONTENTHUB`, `Werror`), so most likely another compiler
release; the QML plugin has come from the same build environment since item 11 began. The plugin
rebuilt with 0003 is the same file as before (`9f37c44d...`).

**Asserts stay on, as in UBports' package.** UTDeck asked whether to build with `QT_NO_DEBUG`. The
package is built with dh's default build type (`None`), and qtmir's CMake defines `QT_NO_DEBUG` only
for RelWithDebInfo, so UBports' own library keeps its asserts (it holds this one's text). The port
builds the same way and fixes the assumption instead.

**Live test** (`tools/phone-debug/qtmir-minimize-test.sh`: the library bind-mounted from a tmpfs, a
Lomiri restart; the maintainer's OK). `tools/phone-debug/x11-iconify-test.py` maps a window that
iconifies itself at every focus loss, as SDL does. The same boot's journal already had the assert and
the abort at 20:40 (UTDeck's run with the packaged library), which left `:0`'s socket behind, so the
new Lomiri served X11 on `:1` and the test ran there. The maintainer opened the switcher and brought the
window back from its card three times:

```
   2.0 s focus out: iconifying (WM_CHANGE_STATE IconicState)
   2.2 s WM_STATE Iconic
   2.8 s focus in
   2.8 s WM_STATE Normal
   ... (twice more)
done: 3 focus losses, 3 iconify requests, 3 returns from Iconic to Normal; window destroyed
```

Lomiri kept running (the same process, no assert), the window came back each time, and qtmir never
needed its fallback (every return found a real state to restore to). Not yet: an image, and Desk Job.

### 12. Device access, memory and per-phone names

Goal: UTDeck's runtime starts here without workarounds.

Planned steps:
1. Already fine: KGSL, the dma-buf heaps, `uinput`, zram, cgroup v2 with the memory controller,
   `futex_waitv` (Wine's fsync).
2. To check: `hidraw` and `/dev/input/*` for controllers; `memory.reclaim` in phablet's cgroup
   (stage 5.3 of UTDeck had to use `/proc/<pid>/reclaim` on 5.4); the GPU's kgsl files readable for
   the overlay (`/sys/class/kgsl/kgsl-3d0/`).
3. UTDeck's sampler and boost: this phone's four CPU clusters (`policy0`, `policy2`, `policy5`,
   `policy7`; the sampler broke on the Nothing Phone (1) by assuming stone's `policy6`) and its
   thermal sensor names (item 7).
4. Missing pieces are added here as udev rules or overlay files, never by loosening the vendor's
   own nodes beyond what UTDeck needs.

### Item 12: Stray held at 24 to 30 fps, UTDeck's boost refused (2026-11-28)

The maintainer: Stray (Direct3D 11 through DXVK, MAILBOX, no frame limit, overlay Full) runs at about
24 to 30 fps at any resolution, although this phone should have about 5 times the CPU and 15 times
the GPU of the Nothing Phone (1). Seen during the game (read-only, then one runtime test):

- **No thread is saturated.** Over 3 s: `RenderThread` 47 % of a core (cpu3), `dxvk-cs` (DXVK's
  command thread) 31 % on **cpu1, a Cortex-A520**, the game thread 27 % (cpu6), the task threads
  16 % and less; 185 % in all. The A520s (cpu0-1) were the busiest cluster (68 %), the prime core
  (cpu7, X4, 3.3 GHz) idle at its 672 MHz minimum. The GPU 70 to 80 % busy at 578 of 903 MHz.
- **UTDeck's boost is refused on this kernel.** `utdeck-boost.py` (stage 3.5: `uclamp_min` 1024 on
  the game's threads every 2 s, as phablet) was running, but every thread read `uclamp.min 0`:
  `sched_setattr` with the clamp flags gives EPERM. This Android 6.1 kernel refuses clamp changes
  without `CAP_SYS_NICE` (`user_check_sched_setscheduler` in `kernel/sched/core.c`: "Can't change
  util-clamps"); stone's and the Nothing Phone (1)'s older kernels do not, so the boost worked there.
  Without it, WALT keeps threads that are each well below a full core on the small cores.
- **The vendor caps the clocks for Android's performance HAL to lift.** `/proc/sys/walt/sched_fmax_cap`
  is `1804800 2707200 2707200 2147483647`: the A520s held at 1.8 of 2.27 GHz, both A720 clusters at
  2.7 of 3.15 and 2.96 GHz, the prime core uncapped. Set by the vendor's
  `init.kernel.post_boot-pineapple_default_2_3_2_1.sh` ("maximum frequency ... when load is not
  detected"); `sched_fmax_cap` is one of the resources of the vendor's performance HAL
  (`vendor/etc/perf/commonresourceconfigs.xml`, `perf2-hal` running), which on Android lifts it on the
  framework's hints (a game in front). Ubuntu Touch sends no such hints, so the cap never lifts. Not
  changed (a vendor value).
- **Hot.** The CPU sensors 79 to 94 °C, `skin-msm-therm` 63 °C (after about 9 minutes of play,
  charging). UTDeck's sampler finds none of this phone's thermal zones ("0 CPU zones, 0 GPU zones, skin
  none": the names here are `cpu-1-2-0`, `cpuss-0`, `gpuss-0`, `skin-msm-therm`; item 12, step 3).

The test (runtime only, the maintainer's game running): UTDeck's own boost (`uclamp_min` 1024 on the
game's 103 threads and the wineserver's) applied as root, then switched off and on three times, 8 s
each, the frame rate from the game's `.frames` file:

| Round | Boost off | Boost on |
| --- | --- | --- |
| 1 | 30.1 fps | 37.6 fps (prime 3244 MHz, GPU 770 MHz) |
| 2 | 30.8 fps | 40.4 fps (prime 1939 MHz, GPU 834 MHz) |
| 3 | 33.1 fps | 41.3 fps (prime 2112 MHz, GPU 834 MHz) |

25 to 30 % more with the boost UTDeck already asks for; the prime core then takes the task threads and
`dxvk-cs` moves to an A720, and the GPU clocks up with the frame rate. The prime core's clock fell
from 3244 to about 2 GHz over the rounds (heat). The boost was left on for the rest of that run.

**What the A520s do** (the maintainer: they should be avoided, for their delay). The scheduler's
switches on cpu0-1 for 3 s (`sched_switch` with the trace's CPU mask set to 0-1, restored after), the
boost on: each about 50 % busy, Stray's own threads 0.7 % (with the boost they have left). The rest:
`pulseaudio` 8.0 %, Lomiri (its scene graph render thread) 6.3 %, the vendor's display composer HAL
5.8 %, Mir's system compositor (USC, `Mir/Comp`) 4.5 %, Steam 2.2 %, `winedevice.exe` 2.0 %,
`thermal-engine` 1.5 %, `kgsl_hwsched` 1.2 %; and 59 % of all interrupts land on cpu0-1. So every
stage between a game's frame and the panel runs partly on A520s (item 17's 19.5 ms from hand-over to
commit). Nothing keeps them off: `cpu_capacity` marks the A520s (379, the A720s 867 and 923, the X4
1024), but Lomiri, USC and the composer are allowed on 0-7, and the Android side's `top-app` and
`foreground` cpusets are empty (the composer sits in the root cpuset). cgroup v2 offers `cpuset`.

Pinned off them at runtime (`taskset` on every thread of Lomiri, USC, the composer and the game's
18 processes, 2-7 against 0-7, three rounds of 8 s, put back to 0-7 after): 54.9 / 44.6 fps (a scene
change), 28.0 / 29.8, 29.3 / 29.7: no difference in the frame rate that shows, but by then the phone was
thermally limited (skin 69 °C, battery 49 °C, CPU 90 to 94 °C, GPU 86 °C, a cooling step on cpu7, every
A720 at the vendor's 2707 MHz cap, about 29 fps even with the boost), so the frame rate is not the
measure; item 17's hand-over to commit latency is, with a cool phone.

**The boost, permanently** (2026-11-28, the maintainer: apply the fix). A root service in UTDeck's
namespace, `io.github.alphaliu01.utdeck.Boost1` (`overlay/system/usr/libexec/giuliac/boost-service.py`,
`giuliac-boost.service`, started by D-Bus on the first call and ended after 5 minutes without one; its
D-Bus policy lets any local user call it): `ClampThreads(u util_min, au tids) -> (u done, u refused)` sets
`uclamp_min` on each thread, keeping its policy, nice value and `uclamp_max`, only on threads whose real
and effective user are the caller's, so it does nothing a user could not do to their own threads on a
kernel without that check. UTDeck's `utdeck-boost.py` (in UTDeck's repository) hands the threads the
kernel refuses with EPERM to it, once per pass, when the phone offers it; elsewhere as before (app
0.3.59). Live (the service by hand, its policy bound at runtime): a test process's 6 threads got
`uclamp.min 1024` ("6 of them through io.github.alphaliu01.utdeck.Boost1"); pid 1 (root's) was refused
(0 done, 1 refused) and kept 0.

Asked before: To decide with the maintainer: how UTDeck's boost gets `CAP_SYS_NICE` here (a root service applying it
to a game's process on request, in UTDeck's namespace like item 17's interface, or the port's own
helper), and whether the WALT cap is lifted while a game holds the panel, as Android's performance HAL
does (a vendor value: only with the maintainer's OK).

### Item 12: a PlayStation pad's raw node (2026-11-28, UTDeck's port item P8)

The maintainer: Tales of Arise (Steam) took the DualShock 4 clone (Bluetooth) only for "press any key"
and ignored it in its menus. UTDeck's stage 4.4 found why (in its repository): Wine's `winebus` takes
Sony (`054c`) and Nintendo (`057e`) pads only through their raw HID node, `/dev/hidraw*` (the pad's own
reports, without a kernel driver's interpretation), which phablet cannot open, so UTDeck's
`controllers.reg` sends them through SDL instead (`Hidraw` = 0). There the pad keeps Sony's IDs but
sends Wine's own gamepad reports, and a game with native DualShock 4 support reads them as Sony's.
UTDeck's Wine patch 0028 shows such a pad as an Xbox 360 controller (`045e:028e`): a fallback. Giving
the raw node to the user is the port's part.

Seen with the pad connected (read-only):
- `/dev/hidraw0` `root:root 0600`, its HID device `0005:054C:05C4.0004` (under `uhid`, as BlueZ makes
  Bluetooth HID devices) bound to `sony`. Its evdev nodes are `root:android_input 0660`, which phablet
  reads already.
- Android's `ueventd.rc` (vendor and system) has `/dev/hidraw* 0660 system system`, but it is not
  applied to this node; systemd's `70-uaccess.rules` gives the seat's user only audio production
  controllers' raw nodes. So nothing opened it to phablet.
- The seat's ACL (systemd's `uaccess` tag) works here: `/dev/uinput` has it.

The fix, [70-giuliac-gamepad-hidraw.rules](../overlay/system/usr/lib/udev/rules.d/70-giuliac-gamepad-hidraw.rules):
the `uaccess` tag on raw nodes whose HID device is bound to a game controller driver (`sony`,
`playstation`, `nintendo`, `steam`). Not `hid-microsoft` or `hid-generic`, which also drive keyboards,
mice and security keys: their raw nodes would let a user program read keystrokes or talk to a key. An
Xbox pad works through SDL without its raw node.

Live (the rule in `/run/udev/rules.d`, gone at reboot; `udevadm trigger` on the node): the node became
`crw-rw----+` with `TAGS=:seat:uaccess:`, and phablet opened it read and write and read a 78 byte
input report (the pad's full Bluetooth report, the one a native DualShock 4 driver decodes). Then
`gptest.exe` (UTDeck's pad probe) in a throwaway Wine prefix on tmpfs, with Wine's default (`Hidraw`
on):

```
creating hidraw device 054c:05c4 with usages 0001:0005
ignoring non-hidraw device 054c:05c4 with usages 0001:0005
XInput controllers:
DirectInput 8 game controllers:  "Wireless Controller" (054c:05c4, type 0x10215)
HID game controllers:            054c:05c4 "Wireless Controller" (usage 1:5, input report 547 bytes)
```

So Wine now gets the real pad, and drops its SDL copy, as its own check intends. But **XInput then has
no controller**: Wine shows a raw PlayStation pad to `hid.dll` and DirectInput only. With `Hidraw` back
on, a game with native DualShock 4 support would get the full pad and a game that reads only XInput
(most of them) would lose it. So UTDeck's `controllers.reg` and patch 0028 stay as they are for now;
using the raw node in games is UTDeck's next step (the pad in both places, or `Hidraw` per game), and
the port no longer stands in its way. SDL's own HIDAPI drivers (the Steam client, SDL programs)
can use the node already.

Then in the game (the maintainer: Tales of Arise still ignored the pad). Neither fix reached it: the
phone still had runtime `11.16-20261128`, whose `winebus.sys` lacks patch 0028 (runtime `.2` was built
but not installed), and the game's prefix keeps `Hidraw` = 0 for `054c`, so Wine did not use the raw
node. The prefix still listed the pad as `HID\VID_054C&PID_05C4&IG_00`.

The maintainer's decision (2026-11-28): both. Games with DualShock or Switch Pro support get the real
pad through its raw node, and the Xbox 360 fallback stays for the others. That is UTDeck's work (its
`controllers.reg`, Wine's `winebus` and the runtime); the port's part is this rule, in the next image.

To check after the next image: the rule from boot, a pad connected after boot (the rule acts on `add`
as well), and a keyboard's raw node still closed.

Image `402c7ccc...` (2026-11-28): the boot log as before (no new errors). The pad connected after boot
got `TAGS=:uaccess:seat:` and the ACL, and phablet opened the node read and write. The first connection
sent no report in 2 s and dropped 24 s after connecting, by itself (the maintainer), with nothing in
BlueZ's or the kernel's log. Reconnected: 30 s untouched, still connected; then 10 s on the raw node,
625 reports (`0x11`, 78 bytes, 62.5 a second, the first at once), closed; still connected 30 s after.
So opening and closing the node does not drop the pad; the first drop was the clone's own (to watch
if it repeats). The keyboard check waits for a keyboard to pair.

### Item 12: a CPU floor in a user's own cgroups (2026-11-29, UTDeck's port item P11)

UTDeck's stage 6.2 (in its repository) wants the boost as a floor on the game's own systemd scope
instead of a `uclamp_min` on each thread through `Boost1`: `cpu.uclamp.min` (the lowest utilization the
scheduler assumes for a group's tasks, so the lowest clock it asks the governor for) written once, and
inherited by every process the game starts. phablet may write the file in the game's scope, but the
floor was never applied: a process in it kept `effective uclamp.min 0` in `/proc/<pid>/sched`.

Why: a group's effective floor is the lower of its own and its parent's, up to the root, and the
kernel raises a task's floor to its group's effective one (`uclamp_tg_restrict` in
`kernel/sched/core.c`). Read from the phone (kernel 6.1.175, systemd 255, cgroup v2 with `cpu` delegated
to the user's manager):

| Group | `cpu.uclamp.min` | the file's owner | processes directly in it |
| --- | --- | --- | --- |
| `user.slice` | 0.00 | root | none |
| `user.slice/user-32011.slice` | 0.00 | root | none |
| `user.slice/user-32011.slice/user@32011.service` | 0.00 | root | none |
| `.../user@32011.service/app.slice` | 0.00 | phablet | none |

The third is root's although the group is the user's: systemd's delegation gives the user what is below
it, not the group's own settings. Every group below the four also had 0.

Live (the values written by hand, back to 0 after; the cgroup filesystem is in memory, so nothing
outlives a reboot), a test scope with a floor of 50 % and a `sleep` in it:

| Floors above the scope | the scope's process |
| --- | --- |
| all 0 | `effective uclamp.min 0` |
| the three root groups `max`, `app.slice` 0 | 0 |
| the three root groups and `app.slice` `max` | 512 (50 % of 1024) |
| `app.slice` back to 0 | 0 |

A new scope with no floor of its own still read 0 with all four at `max`, and the login sessions'
scopes (root's, under `user-32011.slice`) kept 0. So lifting the groups above allows a floor below and
boosts nothing by itself, since no process sits directly in them (cgroup v2 allows processes only in
the leaves once a controller is enabled below) and every new group starts at 0.

The fix, [zz-giuliac-uclamp.conf](../overlay/system/usr/lib/systemd/system/user@.service.d/zz-giuliac-uclamp.conf):
a drop-in on `user@.service` (each user's own systemd) whose `ExecStartPre` runs as root (the `+`
prefix) and writes `max` to `user.slice`, `user-<uid>.slice` and `user@<uid>.service` before the user's
manager starts, so every user and every login gets it, as those groups are made again. A failure (a
kernel without the files) is ignored (the `-` prefix) and does not stop the login. systemd has no
setting for these files and never writes them, so the value stays. `cpu.uclamp.max` stays `max`, as it
is. Checked on the phone with a runtime copy of the drop-in: systemd reads it with the uid in place of
`%i`, and a throwaway unit showed its `$$` reaching the shell as one `$`. It runs for real from the
next boot.

`app.slice` is phablet's and is made by the user's manager after this drop-in has run, so it is
UTDeck's to lift, with the game's scope (phablet may write both). Hardware safety: a floor only asks
the governor for a higher clock within the vendor's frequency table and caps, as `Boost1` does; the
thermal rules still lower the allowed maximum. Until this image is in, UTDeck keeps `Boost1`.

To check after the next image: the three groups at `max` from boot, every group below them at 0, and
a floor written in a test scope (with `app.slice` lifted) applied to its process.

Image `36966149...` (2026-11-29): the boot log as before (no new errors). The drop-in's line ran
(exited, status 0), the three groups read `max` from boot, and the 9 groups below them 0; Lomiri and
PulseAudio kept `effective uclamp.min 0`. A test scope with a floor of 50 %: 0 with `app.slice` at 0,
512 with `app.slice` at `max` (written as phablet), 0 again after (put back).

### Item 12: a "game in front" interface (2026-11-30, UTDeck's port item P1)

What Android's performance HAL does for a game and nothing did here (see "Stray held at 24 to 30
fps" above): the vendor's clock caps (`/proc/sys/walt/sched_fmax_cap` `1804800 2707200 2707200
2147483647`, the A520s at 1.8 of 2.27 GHz and both A720 clusters at 2.7 of 3.15 and 2.96 GHz) stay
until a hint lifts them, and one thermal order cannot suit every game. UTDeck's baseline (in its
repository): Stray ends held by the GPU, Tales of Arise by the X4 alone, Ys IX by the GPU and the A720s
at 499 MHz. UTDeck asks for both through one interface in its namespace,
`io.github.alphaliu01.utdeck.Performance1`: one call when a game comes to the front, with one of five
thermal balance levels chosen per game in UTDeck, and the end of it when the game leaves or its
process ends.

**The vendor's hints** (read-only, 2026-11-30). The perf HAL is `vendor.qti.hardware.perf2-hal-service`,
an AIDL service (`vendor.qti.hardware.perf2.IPerf/default`, version 1). Its hints are in
`/vendor/etc/perf/perfboostsconfig.xml`, 22 of them: app launch (`0x1081`, its types 6 and 9 the game
launch boosts, 2 s), scroll, drag, rotation, the frame rate's scheduler settings (`0x1094`, `0x109B`)
and the early wakeups (`0x1098` to `0x109A`) are all boosts of at most a few seconds or tunings for a
frame rate. Only one is sustained and lifts the caps: "Performance mode" (`0x1091`, no timeout, held
until released). It sets `MPCTLV3_SCHED_FMAX_CAP` for the four clusters and
`MPCTLV3_SCHED_MAX_FREQ_PARTIAL_HALT` (a cap WALT applies while cores are partly halted, 1190400 here)
to `0x7FFFFFFF` (none), but also raises the minimum clocks to 1785, 800, 1670 and 1785 MHz and adds a
uclamp boost, an LLCC (the system cache's bandwidth) vote and an idle bias, for as long as it is held.

**The maintainer's choice** (2026-11-30): the caps only. A perf lock through the vendor's HAL with
exactly the cap resources of Performance mode at its values, and nothing else from it: no raised
minimum clocks, and the cores still parked at idle. The HAL puts the vendor's values back when the
lock is released.

**Reaching the HAL from Ubuntu Touch.** Through libgbinder's Python binding (`python3-gbinder`, as the
display service reaches its HAL). The interface is not published; its methods were read from the
vendor's own client library (`/vendor/lib64/vendor.qti.hardware.perf2-V1-ndk.so`: the C++ signatures
of `BpPerf`, and each method's transaction code where it calls `AIBinder_transact`). They are numbered
in alphabetical order: `perfHint` 7, `perfLockAcquire(int handle, int duration, int[] resources,
int[] reserved) -> int` 11, `perfLockRelease(int handle, int[] reserved)` 13. What the vendor's own
client (`libqti-perfd-client.so`) sends in `reserved`: the caller's thread id and process id; it takes
1 to 64 values and refuses a negative duration. Duration 0 holds the lock until it is released.

**The thermal balance levels** (the maintainer: all five now). Every level keeps the two stages of
item 23 on `skin-msm-therm`, 55 °C (released below 53 °C) and 62 °C (below 59 °C), and the vendor's
own limits above them; a level only changes which device gives way at which stage, and how far. "A
middle step" is the middle entry of the device's own frequency table: 2188.8 MHz for cpu2-4 (32
steps), 2035.2 MHz for cpu5-6 (29) and 2112.0 MHz for cpu7 (31).

| Level | At 55 °C | At 62 °C |
| --- | --- | --- |
| 1 cpu-max (as before, the boot's rules) | the GPU, the A720s, the A520s | the X4, never below 2.5 GHz |
| 2 cpu | the GPU, the A520s | the A720s and the X4, each down to its middle step |
| 3 balanced | every device | |
| 4 gpu | the A520s, the A720s; the X4 down to its middle step | the GPU |
| 5 gpu-max | the X4, the A720s, the A520s | the GPU, never below 680 MHz |

Level 5 is level 1 mirrored: 680 MHz is 75 % of the GPU's 903, as level 1's 2.5 GHz floor is of the
X4's 3.3 GHz.

**How a level is switched.** thermal-engine reads its rules only when it starts, and item 23 found that
it does not release a device it stops controlling. So a switch, about 0.1 to 0.2 s:
- stops the engine (Android init's `ctl.stop thermal-engine`, with the container's `setprop` through
  `lxc-attach`, as `mark-boot-successful` runs `bootctl`);
- binds the level's file (`/usr/share/giuliac/thermal-engine/levelN-name.conf`) over
  `/android/vendor/etc/thermal-engine.conf`, on top of the Halium overlay's level 1, which stays
  under it (the two paths of the vendor's directory are one shared peer group, so the container sees
  it); level 1 is that bind taken away;
- sets the five devices it steers (`cpu-cluster0` to `cpu-cluster3`, `gpu`) back to no limit;
- starts the engine again, which steps them down again from there if the skin is past a set point.

**The interface**, [performance-service.py](../overlay/system/usr/libexec/giuliac/performance-service.py)
(`giuliac-performance.service`, started by D-Bus on the first call, as `Boost1`; its policy lets any
local user call it, as `DisplayTiming1`'s does):
- `Hold(u level, u pid) -> (u id)`: lifts the caps and sets the level (0: the port's default, 1) until
  process `pid` ends (pid 0: until the caller leaves the bus) or `Release(id)`. As with `RequestCap`,
  the newest hold's level wins; after the last one, the caps and level 1 come back.
- `Release(u id)`.
- Properties `Version` (1), `Levels` (`a(us)`: the five as number and name), `Level`, `Boosting`, with
  `PropertiesChanged` when the last two change.
- It ends 5 minutes after the last hold. Its state (the lock's handle, the level) is kept in
  `/run/giuliac-performance.json`, so that its next start, or `ExecStopPost` after a crash, releases a
  lock and a level it left behind.

**Live** (2026-11-30, the maintainer's OK; skin 33.6 to 35.7 °C, so no rule acted; everything from
`/run` and bind mounts, put back after):

| Test | Result |
| --- | --- |
| the perf lock alone, 15 s | `sched_fmax_cap` `2147483647` on all four and the partial halt cap too, from 1 s to 15 s; `policy2`'s maximum 3148.8 MHz; released: `1804800 2707200 2707200 2147483647` and 1190400 again |
| levels 2, 3, 4, 5, then 1 | each in 0.1 to 0.2 s; the engine running; its active settings (`thermal-engine-v2 -o` in the container) exactly the level's rules, floors included; all five devices at 0; level 1 with only the overlay's bind left |
| the GPU floor's unit (a probe rule on the GPU alone at 30 °C, floor 680000000, sampled every second) | the GPU's maximum 903, 834, 770, 720, then 680 MHz, held there for 16 s: the floor is in Hz; level 1 again: 903 MHz, state 0 |
| the service over D-Bus (its policy bound at runtime) | `Hold(4, a process's pid)` as phablet: Level 4, Boosting, the caps lifted; level 7 refused ("no level 7 (1 to 5)"); `Hold(5, 0)` from a bus client: level 5 while it ran, level 4 back when it left; the process ended: level 1 and the vendor's caps back, the lock released |
| a crash (`kill -9` of the service while holding level 3) | the caps and level 3 left behind, as expected; `--reset` released the lock (handle 87) and put level 1 back |

Hardware safety: the caps lifted are the vendor's own resource values from its own Performance mode,
set and put back by the vendor's HAL; the levels use only the vendor's frequency tables, and the skin
set points and the vendor's own limits are the same at every level.

UTDeck's part (in its repository): `game-run.sh` calls `Hold` with the game's level and process when the
service exists, as it calls `RequestCap`.

To check after the next image: the service started by D-Bus on the first call, and a game's run
through UTDeck at each level.

Image `41880290...` (2026-11-30): the boot log as before (no new errors; the BlueZ start race of item 21's
last image did not come back), the vendor's caps and level 1 at boot, `giuliac-performance.service`
inactive and activatable. With the maintainer's OK, as phablet, `Hold(2, a 10 s process)`: D-Bus started
the service, the caps lifted (perf lock 18) and level 2 loaded; when the process ended, level 1 and the
vendor's caps came back. A game's run at each level waits for UTDeck's `game-run.sh`.

### Item 12: the perf lock's client and a level switch on a hot phone (2026-11-30, UTDeck's P1 follow-ups)

UTDeck's first game with a hold (Stray at level 4, UTDeck's `stage6.9-thermal-levels.md`) found the
level working but the caps not lifted: `sched_fmax_cap` read the vendor's values throughout. Its port
items document also asked about a level switch on a hot phone, which left devices without their limit
for up to about 75 s.

**The perf lock was dropped.** The perf HAL runs in Android's container, which has a pid namespace of its
own (the HAL is 3453 outside, 839 inside). The service passed its own thread and process id as the
lock's client, as the vendor's client library does. That id does not exist inside the container, and
the HAL drops a lock whose client is gone ("Client %u does not exist, remove lock", `libqti-perfd.so`).
It checks at irregular times: with the old client, the lock went after 6.2 and 9.4 s in UTDeck's tests,
held at least 30 s in one of mine and went after 17 s in another. The earlier tests here (15 s and 10 s)
read the caps before that check.

The fix: for each lock, the service starts a keeper inside the container (`lxc-attach`, a shell that
prints its pid there and becomes `cat` on a pipe from the service). The keeper's pid inside is the
client, for the thread id too. The release ends the keeper. If the service ends in any other way (a
crash, SIGKILL), the pipe closes, the keeper ends, and the HAL drops the lock by itself.

**What the engine does on a restart.** Probe rules on the skin at 30 °C (the phone at 35 to 36 °C, so
"hot"), sampled every second, stepped all five devices to state 7. Then the engine was restarted with
other rules and no reset (`tools/phone-debug/thermal-switch-test.py`):

| Device | Under the new rules | What the engine did |
| --- | --- | --- |
| the GPU | still at 30 °C (hot) | set it to 0 itself on its first sample, then stepped 1, 2, ... a sample |
| the X4 | at 45 °C (cool) | left it at 7 |
| the A520s and A720s | not steered | left them at 7 |

So skipping the reset for a device the new level steers would not help: the engine itself starts a hot
device from no limit. Its binary has no setting for a starting state.

**The bridge** (the maintainer's choice). Before the switch, every device the engine has throttled is
held at the clock limit in force then, through the kernel's user limit:
- `scaling_max_freq` of the cluster's cpufreq policy for a CPU cluster;
- `devfreq/max_freq` for the GPU.

That user limit is separate from the engine's, and the kernel applies the lower of the two. The held
clock is never below the new rule's floor for the device. A device's bridge ends, with its user limit
back at the top of its table, at the first of:
- the engine has stepped the device back to the state it had;
- the device's sensor is below the clear point of the new level's rule for it, or the new level has no
  rule for it;
- the time the engine needs to step back that far has passed, (state + 2) samples (a floor can stop the
  engine short of the old state).

The values written are the ones already in force, all from the vendor's tables. The X4's states do not
match its listed table one to one (35 states, 31 frequencies listed without its top ones), so the bridge
reads the limit in force rather than converting a state. The service checks its bridges every second,
keeps running until they are over, and keeps them in `/run/giuliac-performance.json`, so that `--reset`
after a crash puts the user limits back.

**Live** (2026-11-30, the maintainer's OK; skin 35 to 38 °C; files in `/run`, put back after):

| Test | Result |
| --- | --- |
| a lock for a keeper, 95 s, then 240 s, the caps read every second (`tools/phone-debug/perf-lock-test.py`) | lifted from 0 s to the end both times; released: the vendor's values |
| the keeper ended with no release | the caps back 14 s later, the HAL's own drop |
| a lock for the service's own pid, as before | dropped after 17 s in one run, held 30 s in another |
| the bridge: probe rules A (all at 30 °C) to state 7, then rules C through the service's own switch | the GPU (still hot) held at 500 MHz while the engine stepped back 0 to 7, released at 7, then on down from 422 MHz with no jump; the X4 (hot, floor 2995.2 MHz) held at the floor instead of 2880, the engine stopping at the floor (state 5), released after 9 samples; cpu2-4 (cool under C) and cpu0-1 and cpu5-6 (not steered) released at once; level 1 after: every user limit at the top of its table |
| the service over D-Bus (its new file bound over the installed one), `Hold(4, a 110 s process)` as phablet | the caps lifted for all 110 s, client 4989 in the container; when the process ended: level 1, the vendor's caps, the lock released |

Image `7c8a38d7...` (2026-11-30): the boot log as before (`console-setup` fails on the read-only root as
on the last boot), the vendor's caps, level 1 and every user limit at the top at boot. With the
maintainer's OK, as phablet, `Hold(4, a 70 s process)`: D-Bus started the service, `Level` 4 and
`Boosting` true, the caps lifted for all 70 s (client 2849 in the container); when the process ended,
level 1 and the vendor's caps came back and the lock was released.

### Items 23 and 12: the skin stages at 62/66 °C, a battery guard and clock ceilings (2026-11-30, UTDeck's 6.9)

UTDeck's 6.9 measured Stray and Tales of Arise at several levels on image `7c8a38d7...`. At a skin
stage the phone can spend about a fixed power, and the engine's stepping decides the mix, not the game.
The maintainer then allowed higher skin stages: only the device's safety limits them, since the phone is
held in a controller. UTDeck asked for three things; the third (floors set per level) only if the
second is not enough, so it is not done.

**1. The skin stages at 62 and 66 °C, with a battery guard.** `skin-msm-therm` reads hotter than the
surface (horae's estimate is about 11 °C below it). A higher skin stage moves the battery up too, so a
guard on the battery keeps it inside the vendor's own limits, read from the device tree (`oplus,comm`):

| Vendor value | °C |
| --- | --- |
| the charger's regions (`batt-them-thr`) | -10, 0, 5, 12, 16, 35, 45, 53 (above 53 °C most likely no charging) |
| power off (`poweroff_high_batt_temp`, `poweroff_emergency_batt_temp`) | 72, 77 |

The maintainer's values: stage 1 at 62 °C (released below 60 °C), stage 2 at 66 °C (released below
63 °C), the same gaps as before; and the guard at 50 °C on the battery (released below 48 °C), 3 °C
under the vendor's 53 °C. Each level keeps its order and floors. The guard is five more rules in every
level's file, one per device, on the kernel's `battery` zone (the battery's own temperature).

Checked first with probe rules (the maintainer's OK):
- the engine takes `battery` as a sensor;
- with two rules on one device, the stricter one wins: the GPU with a hot skin rule and a cool battery
  rule stepped down, and so did the X4 with a cool skin rule and a hot battery rule.

All five files loaded into the engine in turn: 10 sections each, all active as written.

**2. Clock ceilings in a hold.** `Performance1` version 2:

| Member | What it does |
| --- | --- |
| `HoldProfile(u level, a(su) ceilings, u pid) -> (u id, a(su) set)` | `Hold` with a ceiling per device, each (device, kHz; 0 for none); returns the ceilings as set |
| property `Tables` (`a(sau)`) | each device's clocks, kHz, lowest first |
| property `Ceilings` (`a(su)`) | the ceilings in force now, empty without one; in `PropertiesChanged` |

- **Devices** by their cpufreq policy (`policy0` the A520s, `policy2` cpu2-4, `policy5` cpu5-6,
  `policy7` the X4) and `gpu`, so UTDeck names no phone. The clocks are in kHz for every device.
- **The X4's table** is its listed clocks plus its four boost clocks (3110.4 to 3302.4 MHz, listed
  apart in `scaling_boost_frequencies`), 35 entries, one per cooling state.
- **A ceiling** is rounded down to an entry of the device's own table (below the lowest, the lowest),
  so it never goes above the top and only lowers a clock. The newest hold's ceilings win, as its level
  does; a plain `Hold` has none.
- **How it is set:** through the same user limits as the bridge (`scaling_max_freq`, the GPU's
  `devfreq/max_freq`). Each user limit is now the lower of the device's ceiling and its bridge, or the
  top of its table with neither. The kernel applies the lower of that and the engine's limit, so the
  thermal rules stay underneath.
- **A hold's ceilings are set before its level switch,** so that a bridge holds what is in force with
  them.
- **Put back** at the release, and by `--reset` after a crash (the state file lists the devices).

The bridge takes the new two rules per device into account. A device's bridge ends early only once
every sensor that steers it is below its clear point. It is held at no lower than the floor of the
rules that are hot at the switch, since a rule without a floor (the guard) can go lower.

**Live** (2026-11-30, the maintainer's OK; skin 33 to 34 °C; files in `/run` and bind mounts, put back
after):

| Test | Result |
| --- | --- |
| the five new rule files, each loaded into the engine | every section active as written, 10 each |
| the bridge test again, with the new code (from state 8) | as before: the GPU held at 422 MHz until the engine was back at 8, the X4 held at its floor until the time bound, the cool and unsteered devices released at once |
| `HoldProfile(4, policy7 2.5 GHz, policy2 2.0 GHz, gpu 500 MHz, a 40 s process)` as phablet, the new service and level files bound over the installed ones | returned `policy2` 1920000, `policy7` 2496000, `gpu` 500000 (rounded down to entries); `Version` 2, `Level` 4, `Boosting` true, `Ceilings` the three; the user limits at those values for all 40 s, the caps lifted; when the process ended, every user limit at the top of its table, `Ceilings` empty, level 1 and the vendor's caps |
| `HoldProfile` with `policy9` | refused: "no device policy9 (policy0, policy2, policy5, policy7, gpu)" |

The phone was idle during the profile test, so it showed the limits, not a clock held below a ceiling
under load. That needs a game, which UTDeck's `.sensors` log records as current/allowed.

Image `23d2818b...` (2026-11-30): the boot log as before (no new errors; `console-setup` fails on the
read-only root as on earlier boots). The engine's active settings at boot are the new level 1: the four
62 °C rules, the X4's 66 °C rule and the five battery rules. The vendor's caps and every user limit at
the top; `giuliac-performance.service` inactive and activatable.

### Item 12: GPU memory in the background (2026-12-07, UTDeck's port item P19)

**The ask.** UTDeck's stage 8.8 keeps Steam's interface running on the GPU (on a rootful Xwayland of
UTDeck's) during games. UTDeck already frees Steam's ordinary memory then (its cgroup's
`memory.reclaim`), but not its GPU memory: 42 MB with no window, up to 688 MB after Big Picture, in
UTDeck's measurements. *KGSL* is Qualcomm's GPU driver (the vendor's `msm_kgsl.ko`). It keeps a state
per process in `/sys/class/kgsl/kgsl/proc/PID/state`: "foreground" (every process's state at its
start) or "background". The file is root's only. UTDeck asked for three things:
1. a way to set its own processes "background" while a game runs;
2. the memory given back at once;
3. what the driver can push out, and where it goes.

**Read in the driver first.** The port has the vendor's open GPU driver sources:
`third_party/kernel/sm8650-modules/qcom/opensource/graphics-kernel/`, files `kgsl_reclaim.c` and
`kgsl.c`. The module is the vendor's and is not rebuilt. The phone has the same files and settings:
`state`, `gpumem_reclaimed`, `max_reclaim_limit` and `page_reclaim_per_call`.

What can go:
- Only memory the process allocated through KGSL itself. Mesa's own buffers and the vendor GL's
  textures qualify.
- Not secure memory, and not some CPU-cached kinds (the rule is in `kgsl.c`, after
  `kgsl_allocate_user`).
- Never imported buffers: the dma-bufs counted in `imported_mem`, such as window buffers shared with
  an Xwayland or Lomiri, and Turnip's shareable images.
- Never a buffer mapped into a sparse binding (a VBO), or one the CPU has touched since it was pushed
  out. The driver marks such a buffer to stay.

How much:
- At most `max_reclaim_limit` pages a process. The vendor sets 51200 pages, which is 200 MB; the
  driver's own default is 7680 pages, 30 MB.
- Each time the driver runs, it takes `page_reclaim_per_call` pages in all: 38400, which is 150 MB,
  shared among the background processes.

Where it goes: KGSL's buffers are shmem pages, and the driver hands them straight to swap through the
vendor kernel's `reclaim_shmem_address_space()`. Swap here is zram (6 GB), which keeps pages
compressed in RAM. So the RAM given back is what the compression saves.

When it happens:
- Only in a pass of kswapd, the kernel's background reclaimer. The driver's shrinker (the callback
  the kernel calls to ask a driver for memory) checks `current_is_kswapd()`. So `memory.reclaim`,
  `drop_caches` and direct reclaim never reach it.
- Even in kswapd, the kernel calls a shrinker only once its scan count reaches 128. That count is the
  shrinker's size shifted down by kswapd's priority, which starts at 12 and drops only when a pass
  frees too little. With one background process at 200 MB, the count reaches 128 at priority 9.

Coming back:
- "foreground" brings everything back at once, in a work item.
- A background process that submits GPU work gets everything back before the work runs
  (`kgsl_reclaim_to_pinned_state()` in each submit path).
- A CPU touch brings a single buffer back.

So "background" is safe for any process, but only an idle one stays out.

**Ask 1: `Performance1` version 3** (`performance-service.py`), two calls:
- `GpuBackground(au pids, u pid) -> (u id, au set)` puts each of `pids` in "background". They stay
  there while process `pid` runs, or while the caller is on the bus when `pid` is 0, or until
  `GpuForeground(id)`. The call returns the processes it set.
- It refuses these, each with a journal line:
  - another user's process;
  - one without GPU memory;
  - the session's own: Lomiri's unit (`lomiri*.service`, which holds Lomiri's Xwayland `:0`) and the
    on-screen keyboard's (`maliit-server.service`). Apps run in scopes, so this never catches them,
    and UTDeck's own rootful Xwayland is allowed;
  - the given `pid`, the process of any `Hold`, and the children of either.
- It returns an error if nothing is left to set. A process named by two calls stays in the
  background until both end.
- `GpuForeground(u id)` ends it.
- "foreground" comes back when the game ends, when the caller leaves the bus, at `GpuForeground`,
  at the service's idle end, and through `--reset` after a crash. The state file records each process
  with its start time, so a pid used again by another process is never touched.
- The service also ends 5 minutes after its last background, not only after its last hold.

**Ask 2: not possible with the vendor's driver as it is.** Nothing outside the driver can make it
reclaim at once: the reclaim function is internal and runs only from kswapd. Three ways would work:
- a port-built `msm_kgsl.ko` with a trigger: this replaces the vendor's GPU driver, and the port has
  never rebuilt a vendor module;
- a kernel change that runs the shrinker as kswapd;
- a higher `max_reclaim_limit`: the shrinker would be reached sooner because its count grows, but
  that changes a vendor value.

The maintainer chose the kernel change (see "Ask 2: the kernel change" below).

**Host check.** The service ran on the computer's session bus, with fake KGSL files for `sleep`
processes:
- It refused the game, a process without GPU memory, a stand-in `lomiri` unit, a missing pid and
  pid 1.
- A process named by two calls stayed in the background until both ended.
- "foreground" came back at the game's end, at the caller's leaving, at `GpuForeground`, through
  `--reset` after a SIGKILL, and at the idle end.

**Live test on the Ace 5** (the maintainer's OK; nothing on storage):
- **Setup.** `tools/phone-debug/gpu-background-test.sh` bind-mounted the new script from a tmpfs and
  stopped the idle service, so that D-Bus started the new one.
- **Test process.** `tools/phone-debug/gpu-background-client.py` is phablet's own GL process with no
  window: 264 MB of KGSL memory in 64 textures, then idle.
- **Pressure.** `tools/phone-debug/memory-pressure.py` takes memory zram cannot compress, in 256 MB
  steps, down to 800 MB available, and reads `/proc/vmstat` and `gpumem_reclaimed` at each step.

| Test | Result |
| --- | --- |
| `GpuBackground` of Lomiri, Lomiri's Xwayland, the keyboard, a root process and the game (a `sleep`) | all refused, each with its reason; an error, since none was left |
| `GpuBackground` of the test process, held by the `sleep` | set; `Version` 3; Lomiri's state stayed "foreground"; the state file lists it |
| pressure from 8.5 GB available (6.9 GB of page cache) | nothing pushed out while kswapd dropped the cache to 1.5 GB (`slabs_scanned` 0: no shrinker called); at 1.9 GB available the shrinkers were called and the driver pushed out 199.5 MB within 0.6 s, its 200 MB limit, of the 264 MB |
| the `sleep` ended | "foreground"; all 199.5 MB back within 2 s |
| pressure again, from 7.5 GB free (the cache already gone) | the 800 MB floor reached before kswapd ran: nothing pushed out |
| a second test process, held by the first: the first named too | the first refused as "a game's" |
| the service killed with SIGKILL | `--reset` (its `ExecStopPost`) put the process back in "foreground" and removed the state file |
| `GpuForeground(id)` | "foreground" at once |

There was no GPU fault in the kernel log. Afterwards the test was removed: the image's script
(`9412cc17...`) is back and no tmpfs is left. Not tested: a background process that draws getting
its memory back. That is read in the driver only; the pressure run with the drawing process never
got far enough to reclaim.

**What it means for UTDeck.** On a phone with memory to spare, "background" moves nothing. The
driver gives the memory up only when kswapd struggles, which is when the memory is needed. In the
test, that came after 6.6 GB of the 8.5 GB available had been taken. At most 200 MB goes per process,
and only from a process that has stopped drawing, so Steam's windows closed first matter most. UTDeck
passes pids as seen outside any container, and reads `gpumem_reclaimed` for what moved. (Written
before the kernel change below, which makes the memory move at the call.)

**Ask 2: the kernel change (the maintainer's choice, the same day).**

Two simpler kernel ways were ruled out first:
- *The kernel's shrinker debug files* (`CONFIG_SHRINKER_DEBUG`, whose `scan` file calls one
  shrinker): off in this kernel. Turning it on adds fields to `struct shrinker`, which the vendor's
  compiled modules (KGSL among them) lay out without them. Even then the call would not come from
  kswapd.
- *A request handled inside kswapd's own loop:* `kswapd()` is exported and its loop carries Android
  vendor hooks, so changing it could surprise the vendor's code.

What was done, `kernel/patches/0010` (`mm/vmscan.c` only, 139 lines added):
- **The file.** `/proc/sys/vm/shrink_module`, root only. Writing a module's name runs that module's
  shrinkers once: each counts its objects, then is asked to scan all of them.
- **How it runs.** From a short-lived kernel thread (`kswapd_shrink`) with kswapd's flags
  (`PF_KSWAPD`, `PF_MEMALLOC`), so KGSL's `current_is_kswapd()` check passes.
- **Which shrinkers.** The module of a shrinker is the module its `scan_objects` belongs to
  (`__module_address`). Shrinkers that work per memory cgroup are left out (KGSL's does not).
- **What it reports.** The write returns once the calls are done, or fails with `ENOENT` if the
  module has no such shrinker. Reading the file gives the last request: the module, the shrinkers
  called, the objects counted, and the objects reported freed.
- **What it leaves alone.** kswapd itself and every other shrinker, and every structure.
- **Through KGSL.** One request takes up to the vendor's `page_reclaim_per_call` (150 MB in all,
  shared among the background processes). The 200 MB limit per process stays.

Checked on the computer:
- The kernel built with no new warning.
- `vmlinux.symvers` and `Module.symvers` (15664 exported symbols with their checksums) are byte for
  byte the released kernel's, so the vendor's modules and the port's own load as before.
- The patch applies to the fork's `401c752bf` and reverses cleanly. `checkpatch` finds only the
  sign-off lines: no Signed-off-by, by the maintainer's rule, and `Co-Authored-By` in this form.
- The kernel is built from the uncommitted tree, so its release string is
  `6.1.175-halium-g401c752bf56d-dirty`. With symbol checksums on, the kernel compares only the part
  of a module's version string after the release, so modules still load.
- Image `131060129b9c...`; `out/images/boot.img` `e0923ab4...`.

The service:
- After `GpuBackground`, `performance-service.py` writes `msm_kgsl` to the file.
- It asks again every second while the amount pushed out still grows, at most 8 times.
- It logs the result: "GPU background N: X MB pushed out after K requests".
- On a kernel without the file, it logs that the memory moves only when memory is short.
- The host check ran this loop against a scratch file and passed again, with every earlier case.

**On the phone.** This phone does not boot a kernel from RAM with the Halium ramdisk (stage 2, "RAM
boot was the dead end"), so the maintainer flashed the test kernel to `boot_a` (`out/images/boot.img`
`e0923ab4...`). The way back is the release's `boot.img` (`29bde690...`, in `out/release-staging/`),
which `boot_a` held before.

The boot check (boot at 13:49):
- The kernel `6.1.175-halium-g401c752bf56d-dirty`, with `/proc/sys/vm/shrink_module` (`-rw-------`
  root).
- The same 518 modules as on the boot before, compared by name, with KGSL and ntsync among them;
  `/dev/ntsync` is there.
- Failed units: `console-setup.service` only.
- 47 kinds of error message, against 51 and 53 in the two boots before, and none that is in neither.
- No GPU fault. Wi-Fi and mobile data connected.

The file by hand, as root:
- `nosuchmodule`: `ENOENT`, read back as `nosuchmodule 0 0 0`.
- An empty line: `EINVAL`.
- `msm_kgsl` with nothing in the background: 30 ms, read back as `msm_kgsl 1 0 0`, meaning one
  shrinker found and nothing counted.
- As phablet: permission denied.

The reclaim, with the new service bind-mounted as before (the maintainer's OK). Two test GL
processes of 264 MB each, one idle and one drawing every 10 s, were put in "background" with one
`GpuBackground`, held by a `sleep` as the game. No memory pressure.

| When | Idle process | Drawing process |
| --- | --- | --- |
| 2 s after the call | 75 MB pushed out | 75 MB pushed out (the first request's 150 MB, shared) |
| 4 s after | 199.5 MB, its 200 MB limit | 0: it drew at 10 s and took its memory back while still "background" |
| the service | "199.5 MB pushed out after 3 requests" | |
| the `sleep` ended | "foreground", all back within 3 s | "foreground" |

Swap went from 0 to 200 MB and back to 1 MB. No GPU fault. The test was removed afterwards: the
image's script is back and no tmpfs is left. The phone stays on the test kernel. Keeping it means
committing 0010 on the fork's `giuliac-ut` branch, rebuilding (a release string without `-dirty`),
the new hash in `tools/fetch-inputs.sh`, and the four external modules rebuilt for that string.

**Committed and built (the same day, at the maintainer's request).**
- **The commit.** `101ab54c2109` on the kernel fork (`git am` of 0010, so its author, date and message
  are the patch's; author and committer the maintainer's GitHub noreply address). Its tree is the
  tested one, and it was pushed to the fork's `giuliac-ut` branch, a fast-forward from `401c752bf`.
  The release tag `v0.1.0-alpha.1` stays at `401c752bf`.
- **The patch file.** `kernel/patches/0010` was regenerated from the commit; only its first line, the
  hash, changed.
- **The source pin.** `tools/fetch-inputs.sh` fetches the kernel at `101ab54c2109`.
- **The kernel.** Rebuilt from the clean tree: `6.1.175-halium-g101ab54c2109`, `Image`
  `1374288989d0...`. `vmlinux.symvers` and `Module.symvers` are still byte for byte the release's,
  and there is no new warning.
- **The boot image.** `out/images/boot.img` is `79d58985...`. `out/images/init_boot.img` was put back
  to the release's (`41a48e35...`): a fresh one came out `caf3d7ee...`, again differing from the
  release's in its archive headers only.
- **The development image.** `ubuntu.img` `b3ca51e8...`, `userdata-ut.img` `1d961dae...`. Read back
  with `debugfs`:
  - `performance-service.py` is `65a778ec...` and the D-Bus policy is the new one;
  - `hci_vhci.ko`, `ntsync.ko`, `usb_f_mtp.ko` and the patched `bluetooth.ko` all carry
    `vermagic=6.1.175-halium-g101ab54c2109`;
  - Xwayland is unchanged (`66163a00...`).

**Installed (the maintainer: image installed, `boot.img` flashed to `boot_a`, boot at 14:09).** The
boot check:
- **The kernel.** `6.1.175-halium-g101ab54c2109`, with `/proc/sys/vm/shrink_module`.
- **The files.** `performance-service.py` (`65a778ec...`), Xwayland (`66163a00...`) and the four
  modules are the image's files, with no bind mount on any of them. No test tmpfs, and no
  `ubuntu.img.new` left behind.
- **The modules.** The same 518 as on the release kernel's boot, by name. `ntsync`, `hci_vhci`,
  `usb_f_mtp` and `bluetooth` are loaded; the loaded `bluetooth` has the image's patched module's
  `srcversion`. `/dev/ntsync` is there.
- **The service.** `Performance1` answers `Version` 3 (D-Bus activated).
- **Health.** Failed units: `console-setup.service` only. 46 kinds of error message, against 49, 51
  and 53 in the three boots before, and none that is new. No GPU fault. Wi-Fi and mobile data
  connected; USB in `giuliac_dev` with the gadget bound.
- **Not repeated:** the reclaim test. The installed script is the file tested on the test kernel,
  and the kernel's change is the same commit.

Found
on the way: `tools/make-halium-images.sh` today makes an `init_boot.img` whose files are the
release's but whose archive headers differ (`d501d539...` against `41a48e35...`, most likely the
built files' times). So `out/images/init_boot.img` was put back to the release's, and only `boot.img`
is for this test.

In the overlay for the next image: `performance-service.py` `65a778ec...` (version 3).

### 13. UTDeck's runtime and app

Goal: UTDeck installed as on the other phones: the runtime (Wine, FEX, Box64, DXVK, VKD3D-Proton),
the app, Steam.

Planned steps: install from UTDeck's build; run its console test in all four architectures and
its first-start checks; DXVK's Direct3D 11 test (moved here from item 10, step 4); Steam's library
on userdata.

### Item 13: the app installed (2026-11-27)

UTDeck's newest click (0.3.57) predated UTDeck's last commits (it was built from uncommitted work on
2026-11-25 at 02:07; since then the picture scaling choice, the input test programs and item 17's
`game-run.sh`), so a new one was built from UTDeck's tree at `83f8e03`: the version raised to 0.3.58
in `app/CMakeLists.txt` (as UTDeck's own commits do), `tools/app-build/build.sh` and
`build-click.sh` (`utdeck.alphaliu01_0.3.58.2x_arm64.click`, framework `ubuntu-touch-24.04-2.x`;
checked inside it: the bundled `game-run.sh` is the repository's, with `RequestCap`), installed with
`tools/app-build/install-click.sh` (the click service over adb): `/opt/click.ubuntu.com/utdeck.alphaliu01/current`
is 0.3.58.2x. Room: 198 GB free on userdata, 11 GB of memory. Next: the app's first-time setup (the
runtime from UTDeck's release `runtime-11.16-20261124.2`, Xvfb, Steam and its QR code sign-in), by the
maintainer on the phone; its logs in `~/utdeck-probe/setup-*.log`.

### 14. The first game numbers

Goal: a Direct3D 11 game measured with UTDeck's overlay, the first number for this phone, against
the Nothing Phone (1)'s (Ys IX, Stray and Need for Speed ran at 14 to 18 fps there, the reason this
phone was chosen).

Planned steps: the same games and spots as UTDeck's stage 4.10 game round; frame rate, GPU and CPU
clocks, temperatures, current; with items 6 and 7's settings at stock first, then tuned.

### 15. dolphin-ut

Goal: the Dolphin emulator runs here as on stone (roadmap's former stage 6, step 3).

Planned steps: install dolphin-ut's build; a GameCube and a Wii title; its Vulkan backend on
Turnip and its OpenGL backend on the vendor's driver, compared.

### 16. Firmware pinned

Goal: the vendor and modem builds the port and UTDeck's numbers depend on stay as recorded.

Already done in stage 0 (the crDroid build and ColorOS firmware archived) and kept by turning the
phone's updates off; this item only checks it again before item 14's numbers are published.

## Part D: the display for games

### 17. Level 1: the refresh rate follows the frame cap

Goal: a cap of 30 shows on 60 or 120 Hz, 40 on 120 Hz (three refreshes a frame), 45 on 90 Hz, 60 on
60 Hz: even frame times at the cap, as the Steam Deck does (stage6-new-phone.md section 3; UTDeck's
`stage5.2-frame-limiter.md`).

Planned steps: UTDeck's frame limiter asks for a rate; item 3's switch sets the panel's mode while
the game is in front and puts it back after. Mir reads the rate at start, so first measure whether
a running game follows a live switch (stone: running clients keep their old pacing); if not, Mir
needs to re-read it (item 2's rebuild).

### Item 17 measured: a running client, a live switch, and what makes a cap even (2026-11-27)

Tools: `tools/phone-debug/frame-pacing/` (each script says how it is run). The client is UTDeck's
`gltest` in its game mode (`--gles --interval 0`, no vsync wait, its own limiter sleeping to absolute
deadlines, as MangoHud's "early" method does), on the vendor EGL under Lomiri. A frame is "even" when
the interval between frames retired to the panel (`retire_frame_event`) is the expected number of
refreshes; a "slip" is one refresh more or less (it comes in pairs: one frame late, the next on time).
The panel config was set through the vendor service directly (transaction 6), not saved; every run
ended on config 0 (120 Hz), the service's saved rate (120) untouched.

**1. A running client follows a live switch.** With item 3's Mir patches the switch needs nothing from
the client: a 45 fps client at 120 Hz retired frames 25.0 / 16.5 ms apart (151 / 71, the judder of 45 on
120); switched live to 90 Hz without restarting, 204 of 225 frames came 22.2 ms apart (2 refreshes
each). 30 and 60 fps switched live to 60 Hz: 151 of 151 and 300 of 300 even. So the plan's question is
answered: no further Mir change is needed for the switch itself.

**2. The panel's rates are not the nominal ones.** The slips at 90 Hz came in bursts every 8 s. The
vendor reports the nominal periods (`getDisplayAttributes`: 8,333,333, 16,666,666 and 11,111,111 ns);
the panel's vsync timestamps, on the same monotonic clock the limiter sleeps on, give (`te-period.py`,
6 s each, with the client running):

| Config | Nominal | Measured period | Measured rate |
| --- | --- | --- | --- |
| 0 (`sdc_fhd_120`) | 120 Hz | 8.3209 ms | 120.179 Hz |
| 1 | 60 Hz | 16.6418 ms | 60.090 Hz |
| 2 | 90 Hz | 11.0949 ms | 90.131 Hz |
| 3 (`oplus_fhd_120`) | 120 Hz | 8.3209 ms | 120.180 Hz |

About 0.15 % fast. A cap of 45.000 on 90.131 Hz moves its phase against the panel by one refresh every
8 s, and while it crosses a refresh edge frames slip: 102 of 900 frames in 20 s, in bursts at 2 to 3 s,
10 to 11 s and 17 to 19 s. A cap must be the measured rate divided by n (45.0657, not 45). MangoHud
accepts that: `fps_limit` in its settings file is a float (`std::stof`; v0.8.4's `parse_fps_limit`), its
frame time `1e9 / fps` in nanoseconds; only its environment variable `MANGOHUD_FPS_LIMIT` truncates to
an integer.

**3. With the exact rate, the phase decides.** Caps at the exact rates, 20 s each: 45.0657 on 90 Hz, 6
slips of 901; 30.0449 on 60 Hz, 2 of 601; but 40.0599 on 120 Hz, **186 of 801**: with no drift, the
limiter's phase stays where it happened to start, here near an edge. So `gltest` got a test option
(`gltest-vsync-lock.patch`: `--lock PERIOD_NS N OFFSET_NS`, deadlines every N refreshes at a fixed offset
after a vsync timestamp read from `/sys/class/drm/sde-crtc-0/vsync_event`, which is world-readable), and
the offset was swept (`lock-sweep.sh`, 6 s per offset; slips per about 240 frames):

| 120 Hz, cap 40 (offset in ms) | 0: 2 | 1: 0 | 2: 4 | 3: 6 | 4: 44 | 5: 106 | 6: 98 | 7: 9 | 8: 0 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **90 Hz, cap 45** | 0: 16 | 2: 91 | 3: 79 | 5: 2 | 7: 2 | 8: 0 | 9: 6 | 10: 12 | |
| **60 Hz, cap 30** (of 180) | 0: 0 | 3: 2 | 5.5: 2 | 9: 0 | 12: 78 | 14: 5 | | | |

**4. Why: Lomiri commits a fixed time after the client's swap.** The display driver's event log
(`lock-trace.sh`: 4 s, the trace clock set to `mono` for the run and put back to `local` after;
`trace-analyze.py`), per frame:

| | 120 Hz, offset 1.3 ms | 90 Hz, offset 8 ms (good) | 90 Hz, offset 2.5 ms (bad) |
| --- | --- | --- | --- |
| client swap to the composer's commit (`atomic_commit`) | 19 ms (17 to 23) | 20 ms (16 to 23) | 19 ms (17 to 22) |
| commit after the panel's TE | 3 to 5.5 ms | 4.5 to 9 ms | about 10.5 ms (period 11.1) |
| commit to transfer (`wr_ptr`) | 3 to 6 ms | 3 to 6 ms | 9 to 12 ms |
| frames retired (refreshes apart) | 3: 154, slips 6 | 2: 135, slips 0 | 2: 133, slips 24 |

Lomiri composes and commits about 19.5 ms (plus or minus 3) after the client hands a frame over,
whatever the panel's phase: two refreshes or so of composition latency (Mir's present path waits for
the previous frame's present fence, `real_hwc2_wrapper.cpp`; the rest is in Lomiri, not traced
further). The client's phase therefore sets the commit's phase, and a commit has to arrive before the
next TE (minus about 0.7 ms) or its frame waits one refresh more. One model fits every sweep: the
best deadline offset is (P / 2 minus 20.25 ms) modulo the period P (19.5 ms to the commit, the
limiter's 0.4 ms wake-up, half the 0.7 ms margin), about 0.55 ms at 120 Hz, 7.5 ms at 90 Hz and 4.7 ms
at 60 Hz (the 60 Hz slips predicted at 13 ms, seen at 12). The delay moved by about 1 ms between
sessions, so a fixed calibration is approximate.

**5. 120 Hz has little room.** Lomiri's spread (17 to 23 ms, 6 ms) nearly fills the 120 Hz slot (8.3 ms
less the 0.7 ms margin): 20 s locked at the best offset still slipped 59 of 801 frames at cap 40 and 70
of 602 at cap 30 on 120 Hz, while 30 on 60 Hz slipped 6 of 601. So the lowest panel rate that the cap
divides is the better choice (more room and fewer refreshes, so less power), not the highest one as
proposed under item 18's Q-Sync notes: 30 and 60 on 60 Hz, 45 on 90 Hz, 40 only on 120 Hz.

What this means for the design (to be agreed with the maintainer):
- The service reports each mode's measured period (nanoseconds), not a rounded rate, and gives the
  exact cap for a request (45.0657).
- A limiter that wants even frames locks its deadlines to the panel's vsync at an offset; the service
  gives the vsync reference (a recent vsync timestamp and the period) and the offset. MangoHud's limiter
  has no such option: a small MangoHud patch in UTDeck.
- 40 fps (120 Hz) stays a few percent uneven until Lomiri's composition latency spread is smaller; that
  is Lomiri's own (or a direct display plane for the game: item 18, step 2), not the panel's.

The maintainer's decisions (2026-11-27): the interface in UTDeck's namespace
(`io.github.alphaliu01.utdeck.DisplayTiming1`), so any port can offer it and UTDeck never names a phone;
and the phase lock in UTDeck too (a MangoHud patch).

### Item 17, the service: `io.github.alphaliu01.utdeck.DisplayTiming1` (2026-11-27)

`overlay/system/usr/libexec/giuliac/display-config.py` (item 3's service, one process) now offers two
interfaces: `io.giuliac.Display1` for the slider as before, and the display timing interface for games,
with its D-Bus policy (`io.github.alphaliu01.utdeck.DisplayTiming1.conf`: root owns it, any local user
may call it) and `/run/utdeck` from the unit (`RuntimeDirectory=utdeck`). The service's docstring is the
interface's description; in short:

| Member | What |
| --- | --- |
| `Modes` (a(dt)) | each mode's measured rate and period (ns): 60.0897 / 16641800, 90.1315 / 11094900, 120.179 / 8320900 |
| `RefreshPeriod` (t) | the active mode's period |
| `VariableRefresh` (b), `VariableRange` (dd), `VariableGrid` (t) | VRR, its range, the grid its refreshes snap to (0 = free timing); false here except in the test mode |
| `TimingFile` (s) | `/run/utdeck/display-timing` |
| `RequestCap(d fps, u pid) -> (d cap, d rate, t period, u id)` | the lowest mode the cap divides (within 1 %), the exact cap (45 gives 45.0658 on 90.1315 Hz); held until process `pid` ends (0: until the caller leaves the bus) or `Release(id)`; the newest request wins, the user's rate comes back after the last; no mode fits (28, 48): nothing changes, cap = fps |
| `Release(u id)` | ends a request |
| `GetVsync() -> (t vsync, t period, t offset)` | a recent vsync (CLOCK_MONOTONIC ns), the period, the hand-over offset |

The timing file exists only while a request holds the panel, rewritten about once a second (`period_ns`,
a fresh `vsync_ns`, `offset_ns`); a limiter in the game's process re-reads it each second and snaps each
deadline to `vsync_ns + offset_ns + k * period_ns`. The offset is item 17's (P / 2 minus 20.25 ms) modulo
P. While a request holds the panel the service watches the panel's vsync timestamps (only then: the
watch wakes the service on every refresh) and refines the measured periods: the trimmed mean of
intervals of one period, smoothed (single measurements spread by about 100 ppm, as the vsync interrupt
is switched on and off with the compositor; with the file re-read every second that moves the phase by
0.1 ms at most), kept in `/var/lib/misc/giuliac-display-periods` once the last request ends (no writes
during a game). A first version that counted gaps of several periods was off by up to 230 ppm.

The test mode (plan step 4): while `/run/giuliac-display-vrr-test` exists (root only), the interface
reports VRR from 30 Hz to 120.179 Hz on the 8320900 ns grid, and a request runs config 3 with Q-Sync
mode 3 and OnePlus's 30 Hz minimum (`0x5C00001E`); at release the minimum goes back to 0, Q-Sync off,
then the mode. The timing file then gives the grid (with free timing, `VariableGrid` 0, a port would
offer no file: nothing to snap to).

The user's slider while a game holds the panel: the rate is kept (and saved) and set when the last
request ends, so a game's mode is never changed under it.

Live (2026-11-27; the new script and a combined D-Bus policy bind-mounted from a tmpfs, D-Bus's
configuration reloaded, the service restarted; gone at the next boot): as phablet, `RequestCap` 45, 30,
40, 60, 28, 48 gave 45.0658 on config 2, 30.0448 and 60.0897 on config 1, 40.0598 on config 0, 28 and 48
unchanged; the timing file appeared (0644, root), went away and the panel came back to the user's 120 Hz
when the holding process ended; an unknown pid was refused before anything was held; a client holding a
request on the bus released it by `Release` and by leaving. The test mode: during a request the
connector's `qsync_mode` 1 and `qsync_min_fps` 30, after it 0 and 0, 120 Hz.

The whole chain as UTDeck will use it (`cap-e2e.sh`: `RequestCap` held by the script, then `gltest` with
the exact cap and `--timing /run/utdeck/display-timing`, the algorithm of the MangoHud patch to come;
20 s each, slips of one refresh):

| Cap | Mode | Integer cap, free phase (before) | Exact cap, snapped to the timing file |
| --- | --- | --- | --- |
| 30 | 60 Hz | 70 of 602 (30 on 120 Hz) | 6 of 601, 0 of 601, 0 of 601 |
| 45 | 90 Hz | 102 of 900 | 16 of 901, 10 of 902, 12 of 901 |
| 60 | 60 Hz | | 1 of 1201, 0 of 1201 |
| 40 | 120 Hz | 19 of 199 (5 s) | 28 of 801, 18 of 802 |

30 and 60 fps are even (0 to 1 %), 45 nearly (1 to 2 %), 40 a little less (2 to 3.5 %, Lomiri's spread
on the 120 Hz slot). Next: UTDeck's side (a MangoHud limiter patch reading the timing file, and
`game-run.sh` calling `RequestCap` with the game's process and writing the exact cap as `fps_limit`),
tested here once UTDeck is installed (item 13).

Image: `ubuntu.img` `5671f640...`, `userdata-ut.img` `e13279d6...` (checked inside it: the service, the
unit with `RuntimeDirectory=utdeck`, the D-Bus policy; stage 4 item 16's `bluetooth.ko` as before).

### Item 17, UTDeck's side and a phase found per game (2026-11-27)

**MangoHud's limiter random-walks.** UTDeck's MangoHud (v0.8.4, `fps_limit_method=early`) sleeps
relative to the end of its last sleep, not to absolute deadlines, so its phase against the panel
wanders even at the exact cap. `vkcube` on Turnip (UTDeck's probe; MAILBOX, as games run), MangoHud
loaded hidden, `fps_limit=45.0665` from `RequestCap` (`mangohud-run.sh base`): **457 of 1352 frames off
(34 %)**. So UTDeck got a MangoHud patch: `tools/mangohud-build/patches/0004-fps-limit-on-the-display-s-refresh-grid.patch`
(in the UTDeck repository): with `UTDECK_DISPLAY_TIMING` naming the timing file, each deadline is the
last one plus the target, snapped to the nearest `vsync_ns + offset_ns + k * period_ns`, the file
re-read every 250 ms; no file, the limiter as before. And `tools/ut-probe/game-run.sh` calls
`RequestCap` with its own process (it waits for the game, so the request lasts as long as the game;
the reply is cut, so the game's arguments in `"$@"` stay), writes the exact cap as `fps_limit` and
exports `UTDECK_DISPLAY_TIMING`; no service (other phones): as before. Checked on the phone with the
block cut out of the script: limit 45 became 45.0609 with the file, 28 stayed 28, off did nothing,
the panel back at 120 Hz after.

**The best phase depends on the game.** With the patch and the model's offset (7.49 ms at 90 Hz),
`vkcube` still lost 41 of 270 frames. Swept with its own timing file (`mangohud-sweep.sh`, 6 s each):

| Offset (ms) | 0 | 1.5 | 3 | 4.5 | 6 | 7.5 | 9 | 10.5 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `vkcube` on Turnip through MangoHud, slips of about 270 | 4 | 0 | 0 | 14 | 62 | 143 | 59 | 4 |

The bad zone is centred at 7.5 ms, where `gltest` on the vendor's GLES was cleanest: Turnip's present
path takes about 5.5 ms longer to reach Lomiri. One offset cannot serve every game, and the client
cannot see the panel. The service can: it watches the frames retired to the panel
(`retire_frame_event`) while a request holds a mode.

**The phase search** (`PhaseTuner` in the service): after a warm-up (two 1 s windows in a row with the
game's frames within 30 % of its cap, at most 15 s; before that the frames are Lomiri's or the game's
start-up), it sets 8 offsets over one period in turn (the model's first), each for 0.5 s to settle and
1.2 s to count frames whose interval is not the cap's whole number of refreshes; a window that is not
the game's at its cap is measured again (up to 3 times). It keeps the offset whose neighbourhood is
cleanest (each share smoothed 1, 2, 1 with its neighbours: one late frame is already 3 to 5 % of a
window), then watches 5 s windows and searches again if frames slip clearly more than the search found
there (3 % and 5 points above, at most every 30 s). About 14 s of mixed phases at a game's start. Two
earlier versions were worse: one picked the middle of the longest run of windows under 2 % (noisy,
next to the bad zone), and both counted the first window, before the game runs (85 to 91 % "off" at the
model's offset, every time).

Also changed: a measured period replaces the one in use only beyond 500 ppm (live measurements sat
about 130 ppm above the 6 s measurement with the vsync on throughout, and drifted the stored value; a
port starting from the nominal periods, 1500 ppm off here, is still corrected); a request that no mode
fits (28 fps) gets no timing file and no search, so its limiter keeps its own timing. The test
`gltest` re-reads the file every 250 ms too.

After the search (frames 20 s on of 40 s runs; `mangohud-run.sh grid` and `cap-e2e.sh`):

| Client | 30 fps, 60 Hz | 60 fps, 60 Hz | 45 fps, 90 Hz | 40 fps, 120 Hz |
| --- | --- | --- | --- | --- |
| `vkcube`, MangoHud with patch 0004 | 2 of 601, 0 of 601 | 1 of 1201 | 17 of 902, 2 of 902 | 2 of 802 |
| `gltest` (the same algorithm) | | | 10 of 903 | 2 of 802 |
| `vkcube`, UTDeck's MangoHud as it is (exact cap) | | | 457 of 1352 (whole run) | |

The two clients' bad zones were found where they are (`vkcube` 7.5 to 10.3 ms, `gltest` 10.3 to 0.6 ms at
90 Hz), and 40 fps on 120 Hz is even now too (with the model's offset: 2 to 3.5 %; with `vkcube` and an
earlier version of the search: 3 to 21 %). The VRR test mode and the requests' lifetimes as before.

Left for when UTDeck runs here (item 13): a real game through `game-run.sh` with the runtime's MangoHud
built with patch 0004 (its next runtime release); Steam's own launch (`steam-in-container.sh`) is a
separate path, not changed yet. The phone's stored periods (written by the test versions) were deleted
after the tests, so the shipped calibration applies.

Image: `ubuntu.img` `945f3085...`, `userdata-ut.img` `47fedfa3...` (the service as tested last, checked inside
it; the D-Bus policy and stage 4 item 16's `bluetooth.ko` as before).

### 18. Level 2: Q-Sync

Goal: during a game the panel refreshes when a frame arrives, between 30 Hz (the panel's Q-Sync
minimum) and the mode's rate, so an uncapped game at 47 fps shows 47 even frames.

Planned steps (stage6-new-phone.md section 3):
1. Call `setQsyncMode` from the Ubuntu side (a small binder client through libhybris, or in the
   compositor), on when a game is in front, off after.
2. Read how Mir's Android platform schedules commits: it must commit as soon as the game's buffer
   arrives, not on a fixed vsync tick; best with the game's buffer going straight to a display plane
   (no extra copy by Lomiri).
3. Below 30 fps: show frames twice (LFC), or keep the cap above the minimum.

Hardware safety: only the vendor's own modes and Q-Sync, switched through the vendor's own service;
panel timings, voltages and the device tree are not changed.

### Q-Sync on this panel (2026-11-27)

Tools: `drmprops.py` (a DRM object's properties through libdrm, as root, read-only: the panel
connector is 69, its CRTC 199), `retire-watch.py` (the intervals between frames retired to the panel,
from `/sys/class/drm/sde-crtc-0/retire_frame_event`), `vsync-watch.py` (the panel's TE). The client:
UTDeck's `gltest` in its game mode (`--interval 0 --limit 47`, MAILBOX-like, no vsync wait) on the
vendor EGL, which keeps 47.0 fps steadily (432 of 449 frames 20 to 30 ms apart).

- `setQsyncMode(int disp, QsyncMode)` (transaction 39; the proxy writes the display, then the
  mode): display 0 is the panel (1 gives exception -3); mode 1 (`WAIT_FOR_FENCES_ONE_FRAME`) leaves
  the connector's `qsync_mode` at 0, **mode 3 (`WAIT_FOR_COMMIT_EACH_FRAME`) sets it to 1**, the
  kernel's continuous Q-Sync (`SDE_RM_QSYNC_CONTINUOUS_MODE`); mode 0 back to 0. `qsync_min_fps`
  stays 0 (the driver then uses the panel's 30, `qcom,mdss-dsi-qsync-min-refresh-rate`).
- The panel (`AA577 P 3 A0020`, DSC command mode) has `qcom,qsync-enable`, a 30 Hz minimum, and OnePlus's
  ADFR (`oplus,adfr-config = <0xe51>`, its high-precision modes on). In command mode the driver's
  Q-Sync widens the tear check's window (`_get_tearcheck_cfg`, OnePlus's ADFR can replace its minimum,
  "osync window"); the panel's own TE keeps its beat.
- **Config 0 (`sdc_fhd_120`)**: Q-Sync off and mode 3 give the same: frames retired 25.0 ms (131) and
  16.5 ms (104) apart, so 2 and 3 refreshes in turn, the usual judder of 47 fps on 120 Hz; the TE at
  8.32 ms. Q-Sync has no visible effect.
- **Config 3 (`oplus_fhd_120`, the second 120 Hz config)**: the one timing with an "osync" table
  (`oplus,adfr-osync-hw-stabilize-frame-config-table = <120 90 60>`) and a minimum-rate table of
  120 and 30. Q-Sync off: the same as config 0. **Q-Sync mode 3: frames retired 8.5 ms (142) and
  41.5 ms (92) apart**, 47 a second on average: Q-Sync changes the timing here, but in pairs, worse
  than the fixed grid. The TE still at 8.32 ms. Not understood yet (what `retire_frame_event` marks in
  this mode, whether Lomiri's composition pairs frames, what OnePlus's framework also sets: the
  connector's `high_precision_fps` stayed 0).
- OnePlus's ADFR tables (timing `sdc_fhd_120`): high-precision rates 120, 90, 72, 60; idle minimum
  rates 120, 60, 30, 20, 10, 1 (`/sys/kernel/oplus_display/min_fps` reads 1, `adfr_config` 0xe51).
  Fixed steps, not a variable rate.
- The phone was put back to config 0, Q-Sync off (the service: 120).

Tracing config 3 with Q-Sync (2026-11-27; the display driver's own event log, `sde_evtlog` in the
trace buffer, 3 s with the 47 fps client; `sde-analyze.py` on the PC):

| | Config 0, Q-Sync off | Config 3, Q-Sync mode 3 |
| --- | --- | --- |
| Kickoffs (`sde_encoder_phys_cmd_trigger_start`) | about 21 ms apart (19.5 to 23) | spread, 11.5 to 32 ms |
| Transfers into the panel (`wr_ptr_irq`) | 25.0 ms (77), 16.5 ms (61) | **8.5 ms (82), 41.5 ms (52)** |
| The panel's TE (`te_rd_ptr_irq`) | 8.5 / 8.0 ms only | **8.5 ms (107), 33.5 ms (53)** |
| Transfer after the last TE | 8 ms (all) | 8 ms (85), 33 ms (53) |

So in config 3 with Q-Sync **the panel does vary its own refresh**: with no new frame it waits up to
its 30 Hz minimum (33.5 ms). But a frame kicked off while it waits is not sent until that timeout;
the next one follows 8.5 ms later: the pairs. The reason, from the driver: in OnePlus's mode (OA,
`h_skew` `OPLUS_ADFR`), the window in which an early frame may go out comes from the connector's
`qsync_min_fps` property (`CONNECTOR_PROP_ADFR_MIN_FPS`, read by `oplus_adfr_set_osync_params`);
at 0, as here, the driver closes the window at once ("close osync window at once when osync min fps
is 0"). (The expected present time, `EPT`, is not used for command mode with Q-Sync.)

Who sets `qsync_min_fps` on Android: the composer. Its DRM layer (`libsdedrm.so`, "Setting Qsync min
fps %d", "Setting high_precision_fps %d") and core (`libsdmcore.so`: `OPlusSetQSyncMinFps`,
`OPlusSetHighPrecisionFps`, `OPlusIsQSyncMinFpsForAuto`, "VRR + update qsync mode %u minfps") have
OnePlus's code for it. And the composer service gates OnePlus's mode: in its config update, for each
config the vendor marks as OA (`g_oplus_adfr_panel_modes[i] == 2`), it reads
`persist.oplus.display.vrr.adfr`; if the property cannot be read or is 0, it logs "Get config is OA
mode, no support in GSI, skip it" and leaves the config out. On ColorOS the property is presumably
set; under crDroid (a "GSI" to the composer) it is not (`getprop`: absent). Next: set it and restart
the composer (it is read when the display is created), then repeat the trace.

With the switch (2026-11-27; the maintainer agreeing: `setprop persist.oplus.display.vrr.adfr 1` in the
container, lightdm stopped, the composer service `vendor.qti.hardware.display.composer` stopped and
started, lightdm started): the composer logged "persist.oplus.display.vrr.adfr: 1, ret = 0",
"num_configs = 4". The same trace (config 3, Q-Sync mode 3, 47 fps): **the same pairs** (transfers
8.5 / 41.5 ms, TE 8.5 / 33.5 ms), `qsync_min_fps` still 0. The switch only lets the composer take the OA
config; the minimum has to be given.

How the minimum is given: the composer's `sdm::DisplayBuiltIn::SetQSyncModeLocked(QSyncMode)`
(`libsdmcore.so`) reads the top byte of the value: `0x5C` = the low 24 bits are the Q-Sync minimum rate
(`OPlusSetQSyncMinFps`, "VRR + qsync minfps change to"), `0x5A` = a high-precision rate
(`OPlusSetHighPrecisionFps`), anything else an ordinary Q-Sync mode. The vendor service's
`setQsyncMode` passes the value through. So `setQsyncMode(0, 0x5C00001E)` (minimum 30): the connector's
**`qsync_min_fps` = 30**, and the trace (config 3, Q-Sync mode 3, 47 fps):

| | Minimum 0 (window closed) | Minimum 30 |
| --- | --- | --- |
| Transfer after kickoff | 7 ms (53), 25 to 31 ms (29) | **0 ms (118 of 134)** |
| Transfers (`wr_ptr`) | 8.5 ms (78), 41.5 ms (50) | **20 to 24 ms** (each frame) |
| Retire fence | 8.5 / 41.5 ms | **20 to 24 ms** |
| The panel's TE | 8.5 ms (86), 33.5 ms (51), 8.0 ms (43) | **25.0 ms (75), 16.5 ms (55)**: 134 in 3 s |

So OnePlus's frame-driven mode works: every frame goes to the panel the moment it is ready, and the
panel refreshes only when a frame arrives (about 45 times a second instead of 120). But the TE still
falls on the 8.33 ms grid (16.5 or 25 ms apart): if the TE marks when the panel shows the new frame,
a 47 fps game is still shown 2 and 3 refreshes in turn, as without Q-Sync; what it gains then is
fewer refreshes (power), not even frames. Open: whether the TE is the panel's real scan start in this
mode (a visual comparison, or a camera, decides), and whether OnePlus's high-precision rates (`0x5A`)
give a finer grid.

State afterwards: config 0, Q-Sync off (`qsync_min_fps` 0, `qsync_mode` 0); the switch
`persist.oplus.display.vrr.adfr` stays 1 for now (to be kept or cleared with the maintainer).

Is the panel's refresh tied to its 120 Hz grid in this mode? (2026-11-27; the maintainer's idea: if 47
is possible, 94 is too, so every frame would be shown for exactly 2 refreshes.) The same setup
(config 3, Q-Sync mode 3, minimum 30), the client at 94 and 72 fps:

| Client | Frames sent (`wr_ptr`) | The panel's TE |
| --- | --- | --- |
| 94 fps (10.6 ms) | 8.5 ms (133), then 9 to 16 ms | 8.5 / 8.0 ms (202), 16.5 / 17.0 ms (77) |
| 72 fps (13.9 ms) | 13.5 to 16 ms | 16.5 ms (117), 8.0 / 8.5 ms (67) |
| 47 fps (above) | 20 to 24 ms | 25.0 ms (75), 16.5 ms (55) |

Every TE interval is a multiple of 8.33 ms: **the panel only skips refreshes; the ones it makes stay on
its 120 Hz grid.** So no rate off the grid, neither 47 nor 94. The idea holds in its other form: a cap
is even when one of the panel's own rates is a whole multiple of it, each frame then shown for a fixed
number of refreshes:

| Panel rate | Even caps (refreshes per frame) |
| --- | --- |
| 120 Hz | 120 (1), 60 (2), 40 (3), 30 (4), 24 (5), 20 (6) |
| 90 Hz | 90 (1), 45 (2), 30 (3), 18 (5) |
| 72 Hz (OnePlus's high-precision rate, `0x5A` marker, not tried yet) | 72 (1), 36 (2), 24 (3), 18 (4) |
| 60 Hz | 60 (1), 30 (2), 20 (3), 15 (4) |

Between 30 and 60: 30, 36 (72 Hz), 40 (120 Hz), 45 (90 Hz) and 60 are even. That is level 1 (item 17)
with the multiplier: the service picks the highest panel rate that is a whole multiple of the cap, for
as long as the game runs. The frame-driven mode (config 3 with a minimum) may still lower the power in
games (the panel refreshes about once per frame), to be measured.

Where the grid comes from (2026-11-27, the maintainer's question):
- **The panel, not the stack.** The 8.33 ms grid is in the panel's own TE, read in the kernel driver;
  nothing above the kernel (Mir, Lomiri, libhybris, Halium) touches that signal. OnePlus's own tables
  follow the same rule: idle minimum rates 120, 60, 30, 20, 10, 1 (timing `sdc_fhd_120`) and 90, 45,
  30, 15, 10, 1 (`sdc_fhd_90`), whole divisions of the base rate, written by OnePlus for ColorOS. So
  the same panel on ColorOS refreshes the same way. In command mode the panel holds the frame in its
  own memory and scans it on its own clock; its "variable refresh" skips scans (120/n), it does not
  move them (an inference from these numbers and from how such panels usually work).
- **What was software, and is solved**: the pairs (OnePlus's osync minimum not set, which OnePlus's
  framework sets on ColorOS; given here through the vendor service).
- **Another phone**: Qualcomm's Q-Sync was made mainly for video-mode panels, where the display
  controller makes the timing and stretches the blanking between frames, so a frame can be shown at
  any moment between the minimum and maximum rate. To look for: `dsi_video_mode` with
  `qcom,qsync-enable` and a Q-Sync minimum in the device tree, the same display config service, and
  then this item's measurement (TE intervals following the frames, not whole multiples of the base
  period). Our stack would not be in the way: Mir sends each frame the moment it arrives. OLED flicker
  or brightness shifts at low rates may still limit a panel's usable range.

### VRR-ready without a VRR panel (2026-11-27, the maintainer's question)

The panel stops this phone from showing frames off the grid; it does not stop the stack, nor UTDeck,
from being ready for phones that can. What each layer needs, and how far it is tested here:

| Layer | State | Tested here |
| --- | --- | --- |
| Panel | per device; grid-locked on this one | yes (this item) |
| Vendor control (Q-Sync, its minimum) | `setQsyncMode` mode 3; OnePlus's `0x5C` minimum | yes |
| Mir: a frame committed the moment it arrives | yes: 0 ms from kickoff to transfer in the frame-driven mode | yes, up to the panel's own timing |
| Mir's rate watch (patch 0001) | ignores varying intervals by design | by design; one check with Q-Sync on to do |
| Qt's animations | timer mode on uneven frames, real speed (step 3) | yes |
| UTDeck's presentation | no vsync wait, the limiter paces (UTDeck's defaults) | yes (item 10) |
| UTDeck's limiter policy | needs the phone's capabilities | not yet |

Plan:
1. **A capability interface, not a giuliac-only one** (item 17): the service reports its rates, whether
   it has variable refresh and its range, and how refreshes behave (free timing, or a fixed grid with
   skipped refreshes, as here); UTDeck chooses from that, never from the phone model. This port is the
   reference implementation, under a neutral bus name, so other ports can offer the same.
2. **Back ends per vendor**: the Mir patches and the qtubuntu fix are generic (every Halium port); the
   service's back end is Qualcomm's `IDisplayConfig` (other Qualcomm phones), OnePlus's minimum marker
   OnePlus's own; other SoC vendors need their own.
3. **UTDeck's limiter, two paths**: with variable refresh, any cap from the minimum to the maximum is
   even (1 fps steps), and below the minimum each frame is presented 2 or 3 times (the maintainer's
   multiplier); without it, the even caps from whole multiples of the panel's rates (snapped, or the
   others marked uneven).
4. **Testing the VRR path here**: a test mode in which the service reports variable refresh while the
   phone runs the frame-driven mode, so UTDeck's VRR logic and the whole chain run for real and only
   the panel quantizes. The last step (how it looks) needs a VRR panel: stone's (video mode) is to be
   checked for `qcom,qsync-enable` (`/sys/firmware/fdt`) when it is connected.

stone checked (2026-11-27, read-only over adb: `/sys/firmware/devicetree/base`, world-readable; its
`/sys/firmware/fdt` is root-only and sudo asks for a password over adb): the active panel
(`msm_drm.dsi_display0=qcom,mdss_dsi_m17_38_0c_0a_fhdp_dsc_vid`, "xiaomi m17 38 0c 0a fhd dsc video dsi
panel") is `dsi_video_mode`, but declares **no Q-Sync** (no `qcom,qsync-enable`, no Q-Sync minimum, in
the panel node or its one timing); it has dynamic FPS only (`qcom,dsi-supported-dfps-list`,
`qcom,mdss-dsi-pan-enable-dynamic-fps`: 120 and 60) and dynamic DSI clocks. The only Q-Sync nodes in its
device tree are Qualcomm's reference panels (`qcom,mdss_dsi_sharp_qsync_*`), which stone does not use.
So stone cannot be the VRR test device either; the last step waits for a phone whose panel declares
Q-Sync. (A first `find /proc/device-tree` found nothing: `find` does not follow that symlink.)

The Nothing Phone (1) probed (2026-11-27, read-only over adb; UBports' port `Spacewar`, not ours;
kernel `5.4.289-qgki`, Ubuntu Touch on 24.04, vendor Android 11):

| | Nothing Phone (1) |
| --- | --- |
| Panel | Visionox RM692E5 (`qcom,mdss_dsi_rm692e5_visionox_amoled_120hz_cmd`), **command mode** |
| Modes | 60, 90, 120 Hz (`1080x2400x{60,90,120}cmd`), `qcom,dynamic-mode-switch-enabled` |
| Q-Sync | **not declared** (no `qcom,qsync-enable`, no minimum) |
| Running at | **60 Hz** (panel vsync 16.73 ms; `mirout`: `1080x2400 60.00`), no switch (the maintainer) |
| Mir platform | `mir1-platform-graphics-android2-16` 1.8.0, stock `146cf674...`: **the same build as here and stone's** |
| qtubuntu | `qtubuntu-android` 0.66 `b4f0209`: **the same** (step 3's bug too, seen only at 120 Hz) |
| Vendor display config | HIDL `vendor.display.config@2.0` (stone's interface), not this phone's AIDL one |

So it is where this phone was before item 3: Mir knows only the mode it starts in (60 Hz). Mir patches
0001 and 0002 and the qtubuntu fix apply unchanged; the service would need a second back end for the
HIDL `vendor.display.config@2.0` (stone's `display-mode.py` talks it); everything above the back end
(the D-Bus interface, the slider) is the same. No VRR (command mode, no Q-Sync): at best the same
switching and even caps. Three phones, two vendor interface generations, one Mir and qtubuntu build:
the case for generic layers with per-vendor back ends, and for the Mir and qtubuntu changes going
upstream (UBports), where every port gets them.

## Part E: X11

### 19. Xwayland with libhybris glamor

Goal: X11's own drawing (2D, windows) on the GPU. Today UTDeck's hidden Steam runs on Xvfb and
draws its interface with llvmpipe (the CPU) at 2 to 5 fps.

Planned steps: UBports' `hybris-support/xwayland-hybris` (Droidian's `glamor-hybris` is the same
idea), on this phone's vendor EGL; Steam's window and a few X11 programs measured.

### 20. OpenGL inside X11 programs

Goal: Steam's Chromium (and other X11 OpenGL programs) drawn with the GPU.

What is known: it needs buffers shared with the X server (DRI3), which needs GBM, which needs a DRM
GPU device, which this phone does not have (`card0` and `renderD128` are the display controller's).
Two ways, both open (stage6-new-phone.md section 2):
- Chromium drawing through ANGLE on Vulkan (Turnip), presented by Mesa's X11 WSI with a copy;
- a GBM over Turnip's dma-buf export (new Mesa work).

Planned steps: the ANGLE way first (no new Mesa code); the GBM way only if the copy costs too much.

### Items 19 and 20, read first (2026-12-02, UTDeck's port item P7)

UTDeck's P7 update (its stage 7.3) changes who needs X11 most: x86-64 Linux games under FEX that
present only through X11 (Aperture Desk Job's Vulkan renderer calls `vkCreateXcbSurfaceKHR`), drawing
with UTDeck's x86-64 Mesa (Turnip). An x86 program cannot load libhybris, so a libhybris GL inside X11
programs does not help them. What they need from the X server is **DRI3** (the client hands its GPU
buffers to the server as pixmaps, by dma-buf) and **Present** (the server shows a pixmap in a window).
A **dma-buf** is a kernel handle to a buffer that one process or driver can pass to another; **gralloc**
is Android's buffer allocator, and its buffers are dma-bufs plus metadata. Everything below was read
without changing the phone (files, package data, process lists, logs) or on the PC.

**What runs today:**
- `xwayland` 2:23.2.6-1ubuntu0.8, Ubuntu's own package (not UBports'), unchanged in the root filesystem
  tarball. It is built with glamor (X11 drawing with OpenGL) and DRI3, both through GBM: glamor needs
  the compositor's `wl_drm` or `zwp_linux_dmabuf_v1` and a GBM device ("Failed to get wl_drm, disabling
  Glamor and DRI3").
- Lomiri starts it through UBports' wrapper `/usr/libexec/Xwayland.lomiri` (`MIR_SERVER_XWAYLAND_PATH`,
  `MIR_SERVER_ENABLE_X11=1`). On a hybris device the wrapper sets `EGL_PLATFORM=wayland` and adds `-shm`
  unless `device-info get XwaylandShm` says otherwise; this port sets nothing ("Unknown prop"), so it is
  `-shm`: every window's contents go to Lomiri as shared memory, drawn by the CPU.
- **Starting it:** Lomiri itself listens on `:0` (`/tmp/.X11-unix/X0` and its abstract socket, held by
  `lomiri`), and Mir 1.8.3 (`xwayland_server.cpp`) forks Xwayland when the first client connects, with
  `-rootless -listen ... -wm ... -terminate`. With `-terminate` it exits after its last client, and the
  next connection starts it again. So a game only has to connect to `:0`; nothing has to be started
  before it. UTDeck's test started it on 2026-12-01 at 19:12 ("Starting Xwayland", "XServer is running").
- **Lomiri's buffer protocols:** Mir 1.8.3 has no `zwp_linux_dmabuf_v1` and no `wl_drm` anywhere in its
  source. A client's GPU buffers reach it only through `eglBindWaylandDisplayWL`, which libhybris answers
  with its own protocol, `android_wlegl` (gralloc buffers passed as native handles). So Xwayland's
  windows, to be on the GPU, have to reach Lomiri as `android_wlegl` buffers.
- **The vendor's EGL** (`eglSubDriverAndroid.so`, `libGLESv2_adreno.so`): no
  `EGL_EXT_image_dma_buf_import`; it makes images from Android buffers only
  (`EGL_ANDROID_image_native_buffer`). libhybris adds `EGL_HYBRIS_native_buffer2` (make, serialize and
  import gralloc buffers) and `EGL_WL_bind_wayland_display`.
- **The buffers:** gralloc is the vendor's mapper 4.0 (`android.hardware.graphics.mapper@4.0-impl-qti-display.so`)
  with the QTI allocator service. Turnip on KGSL allocates its shareable buffers from
  `/dev/dma_heap/system` and imports dma-bufs into KGSL (`IOCTL_KGSL_GPUOBJ_IMPORT`). `/dev/dri` has only
  the display controller (`msm_drm`, `card0` and `renderD128`), so Mesa's GBM has no GPU device here.

**Which way buffers can go.** UTDeck's Wayland presenting (its Mesa patch, after Droidian's) already
shows one direction works: Lomiri allocates a gralloc buffer (`android_wlegl`'s
`get_server_buffer_handle`), and Turnip imports its pixel dma-buf and blits into it. The other direction,
a buffer Turnip made taken in by the vendor's EGL, has no extension for it. Unmodified Mesa (26.3's
`wsi_common_x11.c`) uses that other direction: when the server offers DRI3 it allocates its own images and
sends them with `PixmapFromBuffers`. If `DRI3Open` returns no device it assumes the server is on the same
GPU, so the missing DRM device does not stop it. Also: with DRI3 and Present offered, Mesa's CPU path
(`MESA_VK_WSI_DEBUG=sw`) uses MIT-SHM instead of sending each frame through the socket.

**Earlier work.** UBports had a hybris backend for Xwayland's glamor, on its `xwayland-hybris` focal
branch only (Xwayland 21.1.4, Alfred Neumayer, 2023, MIT like the X server). Its 24.04 branches are
plain Debian 24.1.4, and the phone runs Ubuntu's 23.2.6 anyway. The backend:
- makes every window pixmap a gralloc buffer (`eglHybrisCreateNativeBuffer`), which glamor draws into
  through an `EGLImage`;
- hands it to the compositor as an `android_wlegl` buffer, the kind Lomiri takes;
- offers clients `drihybris`, a hybris-only extension for libhybris' own X11 EGL, not DRI3.
Xwayland 23.2.6 still has the backend layer it plugs into (`struct xwl_egl_backend`, beside the GBM
and EGLStream backends); 24.1 removed it. Droidian's `glamor-hybris` is the same idea for Xorg, not
Xwayland.

**Proposed** (to be decided with the maintainer, nothing changed yet):
1. Xwayland 23.2.6, the installed package's own source, rebuilt with a hybris backend ported from the
   focal patches, offering standard DRI3 instead of `drihybris`, in the overlay at `/usr/bin/Xwayland`,
   with `build-rootfs.sh` checking the packaged file as for qtmir and Mir. The wrapper's `-shm` turned off
   through the port's device-info (`XwaylandShm: false`). X11's own drawing (Steam's window, 2D programs)
   then runs on the GPU, and a fullscreen window can go to Lomiri without a copy.
2. DRI3's `BuffersFromPixmap` (the server's gralloc pixmap given to the client): the direction that
   works today.
3. DRI3's `PixmapFromBuffers` (the client's buffer given to the server), what unmodified Mesa uses. To
   find out first: whether the vendor's mapper accepts a gralloc handle built around a dma-buf from
   `/dev/dma_heap/system` (Turnip's heap). If it does, Turnip's frames go to glamor and Lomiri with no
   copy. If not, either a CPU copy into a gralloc pixmap in Xwayland, or a change in UTDeck's Mesa so its
   X11 swapchain uses server pixmaps (`BuffersFromPixmap`) and blits into them, as its Wayland swapchain
   does. A buffer the server cannot take is refused at `PixmapFromBuffers`.

The first steps that run something on the phone (test programs in a scratch folder; no system file
changed): a gralloc buffer made through libhybris, its handle's layout (numbers of fds and ints, the
pixel dma-buf's size); then the import test of point 3.

### Items 19 and 20: the first phone tests (2026-12-02)

With the maintainer's OK: `tools/phone-debug/gralloc-import-probe.py`, plain Python (the phone has no
compiler), run as phablet over ssh from standard input, so nothing was copied to the phone. It uses the
same EGL and GLES an X server's glamor would use: libhybris through glvnd, the vendor's Adreno driver, with no
window (`EGL_PLATFORM=null`, a context with no surface). No root, no system file changed. Two things it
needs, both worth knowing for an Xwayland build:
- Lomiri's loader settings. libhybris is loaded after Python has started, and without
  `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096` and `LD_PRELOAD=.../libtls-padding.so` it stops at
  "cannot allocate memory in static TLS block" (static TLS: per-thread variables the C library reserves
  at start). Xwayland links libEGL from the start, as Lomiri does, but the wrapper should set them anyway.
- A current context before the `eglHybris*` calls. Through glvnd, the dispatcher for libraries with
  more than one EGL vendor, functions that take no display go to the vendor of the current context.
  Without one, `eglHybrisCreateNativeBuffer` returns false with no error and no log line. libhybris' own
  `hybris_gralloc_allocate` called directly worked at the same moment.

**The handle (`layout`).** Every buffer is QTI's `private_handle_t` (magic `gmsm`): 2 fds and 26 ints. The
fds are the pixels and a 32 KB metadata buffer, both exported by the `qcom,system` dma-buf heap. For
300x200 RGBA the stride is 320 pixels (rows padded to 64 pixels) and the pixel buffer 258048 bytes (one
page more than 320x200x4). The layout is linear with every usage tried, including GPU-only (the focal
Xwayland's pixmaps): no UBWC flag (UBWC is Qualcomm's compressed layout, which a CPU or another driver
could not read). The ints hold the width and height (padded and not), the format, a buffer id, the usage,
the size and, per process, the metadata's mapped address.

**The import (`import`).** A gralloc buffer A (300x200 RGBA, linear), then handles imported through
`eglHybrisCreateRemoteBuffer` (libhybris calls the vendor mapper's `importBuffer`, as Lomiri does for
`android_wlegl` buffers). Each one that imports becomes an `EGLImage`, a texture and a framebuffer; the CPU
writes a pattern into the pixel dma-buf that the GPU reads back, then the GPU clears it and the CPU
reads that:

| Case | Pixels | Metadata | Result |
| --- | --- | --- | --- |
| native | A's | A's | 200/200 rows, 4000/4000 pixels |
| reimport | A's | A's | 200/200, 4000/4000 |
| pixels | new, `/dev/dma_heap/system` | A's | 200/200, 4000/4000 |
| both | new | new, zeroed | 200/200, 4000/4000 |
| copied | new | new, a copy of A's | 200/200, 4000/4000 |
| pitch304 | new, rows of 304 px | a copy | 1/200 rows; 2 GPU page faults |

So the open question of point 3 has its answer: the vendor's mapper and EGL take a handle built
around a dma-buf from Turnip's own heap, with metadata the server makes itself (even zeroed). Turnip's
frames can reach glamor and Lomiri with no copy.

The one limit is the pitch: the driver takes it from its own rule (rows padded to 64 pixels), not
from the handle. With rows of 304 pixels it read and wrote with a 320-pixel pitch. The clear ran past the end of
the smaller buffer and the kernel logged 2 write faults (`GPU PAGE FAULT`, block CCU) in the test's own
process; Lomiri was not touched. Turnip's linear images use the same 64-pixel rule
(`fd6_layout.c`: 256 bytes at 4 bytes per pixel) unless a layout is given explicitly. So the server
has to check every `PixmapFromBuffers`: a pitch of exactly the width padded to 64 pixels, a size of at
least that pitch times the height, one plane, no modifier other than linear. It refuses anything else.
Otherwise one client's buffer would make the GPU write outside it, in the X server's own GPU context.

**What this changes in the proposal.** Point 3 no longer needs a copy or a Mesa change for
Turnip's usual images. Still open: whether UTDeck's Turnip offers the X11 swapchain what it needs
(exporting its images as dma-bufs, `VK_EXT_external_memory_dma_buf`), and what pitch its swapchain images
get (a swapchain image with an explicit layout or a modifier list could have a smaller pitch). Both are
UTDeck's side.

### Items 19 and 20: Xwayland with a hybris backend and DRI3 (2026-12-02)

The maintainer chose proposal 1 with the pitch check. `tools/xwayland/` builds Ubuntu's Xwayland
(2:23.2.6-1ubuntu0.8, the installed package's own source from Launchpad, Ubuntu's 29 patches applied)
with two patches of ours (two more came later the same day: opaque depth-24 windows, and opaque
windows without copies with a Mir patch, below),
cross-built for arm64 in Docker like Mir and qtmir. The result goes into the
overlay at `/usr/bin/Xwayland`, and `build-rootfs.sh` stops if the tarball's Xwayland is not the packaged one
it was made for (`1fd212e3...`). The overlay's deviceinfo sets `XwaylandShm: false`, so UBports' wrapper no
longer adds `-shm`.

**The patches.**
- `xwayland-0001`: glamor on GLES asks for `GL_OES_texture_border_clamp`. Adreno offers only
  `GL_EXT_texture_border_clamp` (the same token), and GLES 3.2 has it in core; either is now accepted.
  The focal patches dropped the check instead.
- `xwayland-0002`: the hybris backend, `hw/xwayland/xwayland-glamor-hybris.c`, ported from the focal
  one with libhybris' `android_wlegl` protocol file. Unlike the focal patches it keeps the GBM and
  EGLStream backends: hybris is chosen last, only when neither finds its Wayland protocols (on Lomiri
  neither does). So the binary still works with a desktop compositor, and the focal patches that only
  made the build work without GBM (0003, 0005) are not needed. 23.2.6 already has upstream's GLES colour
  formats (`GL_BGRA`), the main part of focal 0004.
- **What the backend does:** window pixmaps and shared pixmaps are gralloc buffers (BGRA_8888, texture and
  render usage). Other pixmaps are plain GL textures, since each gralloc buffer costs a call to the
  allocator service and a 32 KB metadata buffer; their contents reach Lomiri through window buffers
  anyway. A window's buffer goes to Lomiri as an `android_wlegl` buffer. Before each commit the server
  waits for its drawing (`glFinish`): Lomiri reads the buffer from its own GPU context and
  `android_wlegl` carries no fence, which is how libhybris' own clients behave too. Window buffers are
  multi-buffered, as with GBM.
- **DRI3** (standard, version 1.2; in place of the focal `drihybris`):
  - `PixmapFromBuffers` takes one linear plane (LINEAR or no modifier), 32 bits per pixel, offset 0.
    For each such buffer gralloc allocates its own of the same size and format as a template. The
    template gives the handle the vendor's mapper expects, the pitch the driver will use, and the
    size it needs. The client's buffer is accepted only with exactly that pitch and at least that
    size, and its dma-buf replaces the template's pixels; the template's metadata is kept, the
    rest of it freed. So nothing depends on QTI's handle layout. A refusal is logged on Xwayland's
    standard error ("glamor hybris: refusing a WxH client buffer: ...").
  - `BuffersFromPixmap` gives a gralloc pixmap's pixel dma-buf (linear, gralloc's stride).
  - Formats XRGB8888 and ARGB8888, modifier LINEAR only, so a client lays its images out the way
    the driver reads them. Turnip picks LINEAR from such a list, which gives its default 64-pixel
    pitch.
  - `DRI3Open` fails (there is no DRM device); Mesa's Vulkan X11 swapchain then takes the server to
    be on its own GPU.
- No libhybris header or library is needed to build it: the five `eglHybris*` functions are looked up
  through `eglGetProcAddress` after a libhybris context is current (glvnd sends them to the current
  context's vendor; see the first phone tests). The needed libraries are the same as the package's.

**The build is the package's.** Built unpatched (`NOPATCH=1 REF=...`), it has the packaged binary's needed
libraries and, byte for byte, its read-only data, data, relocated data and unwind tables. The code is the
same size, with 49 bytes different: in 38 instructions the compiler chose other registers or swapped
the operands of a compare. Ubuntu built the package with an earlier point release of the same compiler.
The patched build is reproducible (the same file twice, `6fe3d315...`).

**Live test** (`tools/phone-debug/xwayland-hybris-test.sh`, with the maintainer's OK: bind mounts of the
new binary and of the deviceinfo file with `XwaylandShm: false`, from a tmpfs; removed after). The
DRI3 side was tested with `tools/phone-debug/xwayland-dri3-probe.py`, a plain Python X11 client
(libxcb through ctypes). It does what Mesa's swapchain does: buffers from `/dev/dma_heap/system`, sent
with `PixmapFromBuffers`.

| Check | Stock (with `-shm`) | New |
| --- | --- | --- |
| Extensions | no DRI3; Present, MIT-SHM, GLX | DRI3 1.2, Present, MIT-SHM, GLX |
| Drawing | CPU (no GLES driver mapped) | GPU (libhybris, Adreno's GLES; 40 KGSL mappings) |
| `DRI3Open` | | error 8 (BadMatch), as meant |
| Modifiers for depth 24 | | `0x0` (LINEAR) |
| 300x200, pitch 1280, 258048 bytes, LINEAR | | accepted; the server read the CPU's pattern 4000/4000, its fill reached the client's memory 4000/4000 |
| pitch 1216 (304 px) / one page short / UBWC modifier | | all refused (error 11, BadAlloc) |
| A 600x400 window, four stripes, 15 s | | shown by Lomiri as red, green, blue, white from the top (the maintainer looked), no error in Xwayland's or Lomiri's log |
| GPU page faults | 0 | 0 |

The binary tested live was the build before one change (`3b9db9a0...`): the refusal message was then
at log level 1, which Xwayland does not print without a log file, so it was raised to level 0. Nothing
else changed. Xwayland's log also has three harmless lines from Mesa's EGL (glvnd loads it beside
libhybris, and it looks for an `msm_drm` driver that does not exist).

**Found on the way: Xwayland lives as long as Lomiri.** Mir starts it on the first connection to `:0`
with `-terminate`, but Mir's own window manager stays connected, so it never ends by itself. It ignores
SIGTERM: it inherits a signal mask from the Mir thread that starts it (Mir's own shutdown falls back to
SIGKILL). So a different Xwayland, or a different deviceinfo value, takes effect only after a Lomiri
restart or a reboot. The live test restarted Lomiri for that.

**Still open:**
- A game: UTDeck's x86-64 Turnip under FEX presenting through X11 (Aperture Desk Job), which needs
  Turnip's dma-buf export.
- Pacing: in FIFO mode Mesa's X11 swapchain on Xwayland does not wait for the frame's fence before
  presenting (it does in MAILBOX and IMMEDIATE). It relies on implicit sync, which KGSL may not give, so
  a FIFO game could show frames not yet finished; MAILBOX is the safe setting.
- Cost: the `glFinish` per commit, and one gralloc allocation per window buffer, with ordinary X11
  programs (Steam's client is on Xvfb, not here).

### Items 19 and 20: opaque depth-24 windows (2026-12-02)

Asked from UTDeck's step 3 (`stage6-port-items-for-giuliac-ut.md`, P7). x86-64 `vkcube` under FEX
clears with alpha 0.2 in an opaque window, and Lomiri showed the wallpaper through it. A depth-24 X11
window has no alpha: its fourth byte is undefined, and a desktop Xwayland sends such a window as
`XRGB8888`, which a compositor never blends. `xwayland-0002` sent every buffer as `BGRA_8888`.

**Why Lomiri blends.** Lomiri does not look at the Android format itself. For a buffer from
`android_wlegl`, Mir asks libhybris for its texture format (`eglQueryWaylandBufferWL`), and libhybris
answers RGBA for `RGBA_8888` and `BGRA_8888` and "external" for every other format. Mir also treats
"external" as having alpha (`graphic_buffer_allocator.cpp` in the Android platform). So Lomiri blends
every X11 window, and what decides the result is the alpha the vendor's driver samples. That is also
why UTDeck's Wayland fix works (an opaque swapchain as `RGBX_8888`): the driver samples alpha 1 for it.

**Read on the phone** (`gralloc-import-probe.py opaque`, the maintainer's OK each time, nothing
installed, no GPU fault). Each format was allocated, imported the way Lomiri imports it, and sampled
in a shader:

| Format | Sampled alpha of bytes `10 20 30 33` | Colours | GPU clear in memory | glamor's `GL_BGRA_EXT` upload | `GL_BGRA_EXT` readback |
| --- | --- | --- | --- | --- | --- |
| `BGRA_8888` (today's) | 33: blended | right | `bf 80 40` (B G R) | works | works |
| `RGBX_8888` | ff: opaque | red and blue swapped for B G R bytes | `40 80 bf` (R G B), sampled right | `GL_INVALID_OPERATION` | works |
| QTI `BGRX_8888` (0x112) | not allocated: gralloc refuses it | | | | |

Gralloc refuses `0x112` for any usage, so UTDeck's first idea (a Qualcomm opaque BGRX) is out.
`RGBX_8888` is opaque, and GPU drawing into it comes out right. It cannot take glamor's uploads
(`PutImage` and every CPU fallback), and its bytes are in the other order from a DRI3 client's.

**The fix: `xwayland-0003`**, opaque window buffers for depth-24 windows:
- In 23.2.6 the buffer Lomiri gets for a window is never the window's own pixmap. It is one of the
  window buffers (`xwayland-window-buffers.c`), which glamor fills only by GPU copies from the
  window's pixmap. So only those buffers, for depth-24 windows, are now `RGBX_8888`. The copy
  converts the byte order and drops the alpha. Every pixmap a program draws into stays `BGRA_8888`, so
  uploads keep working.
- A depth-24 DRI3 buffer keeps the client's byte order (`BGRA_8888`), so it is not flipped
  (`check_flip`). Present copies it into the window like any other frame.
- `BuffersFromPixmap` refuses an `RGBX_8888` buffer, which a client would read with red and blue
  swapped. Clients cannot name window buffers, so this is only a guard.
- Depth-32 windows (programs that want transparency) are unchanged, flips included.

What it costs: a depth-24 client buffer the size of its window could be flipped before (no copy, but
blended); now it is copied twice, by Present into the window's pixmap, then into a window buffer.
These are GPU copies, about 3.7 MB read and written each for a 1280x720 frame.

**Live test** (`xwayland-hybris-test.sh`, which now also accepts image `612d5204`'s Xwayland as a
starting point and skips the deviceinfo mount when the image already sets `XwaylandShm: false`; the
maintainer's OK; removed after). `xwayland-dri3-probe.py --opaque` reproduces vkcube's case: four
stripes in a client DRI3 buffer with alpha 0x33, in a depth-24 window, copied (`CopyArea`) or
presented (`PresentPixmap`; `present` for only that). The maintainer's screenshots, read pixel by
pixel, first in windowed mode (`gsettings` `com.lomiri.Shell usage-mode`, set back to `'Staged'`
after), then in phone (staged) mode, presented:

| Stripe | Today's image, windowed | Fixed, windowed, copied | Fixed, windowed, presented | Today's image, phone | Fixed, phone |
| --- | --- | --- | --- | --- | --- |
| red | 255, 32, 50 | 255, 0, 0 | 255, 0, 0 | 255, 37, 70 | 255, 0, 0 |
| green | 85, 255, 50 | 0, 255, 0 | 0, 255, 0 | 111, 255, 70 | 0, 255, 0 |
| blue | 86, 31, 255 | 0, 0, 255 | 0, 0, 255 | 111, 37, 255 | 0, 0, 255 |
| white | 255, 255, 255 | 255, 255, 255 | 255, 255, 255 | 255, 255, 255 | 255, 255, 255 |

Today's values are each stripe plus 0.8 times the wallpaper behind it: Lomiri blends with
premultiplied alpha (colour plus (1 minus alpha) times what is behind). The wallpaper is behind an
X11 window in both modes; in phone mode the window fills the screen, and the rest of it (the
window's black background, drawn by the server with alpha 1) hides the wallpaper, so only the
stripes show it, and looked only "a bit odd" by eye. The first look in phone mode was taken for
solid; the screenshots settled it. The DRI3 probe gave the same results as before (the good buffer
4000/4000 both ways, the three bad ones refused), with no GPU fault.

**Found on the way: Lomiri aborts when an X11 client dies at its first window.** A probe run with a
Python error mapped its window and exited at once. When Lomiri's session check ran, the process was
gone ("ApplicationManager REJECTED connection from app with pid ... as unable to read the process
command line"), Mir's X11 support refused it ("X11 session not authorized for PID ..., rejecting!"),
and Mir aborted ("Mir fatal error: surface observer should have been deleted, but was not (use
count 2)"). systemd restarted Lomiri, so the session's apps closed and the phone locked. The new Lomiri
found `:0`'s socket still there and took `:1`, so a client fixed on `:0` fails until the next reboot.
This is in Mir 1.8.3's X11 code (`libmir1server`), not in Xwayland: the same would happen with the
image's Xwayland or the packaged one. A game that crashes at its first window would do the same. Not
fixed: Mir's sources are in `tools/mir1/` if it is worth a patch.

### Items 19 and 20: opaque windows without copies (2026-12-02, UTDeck's optimization C)

Asked from UTDeck's `docs/ut-deck/graphics-paths.md`, optimization C, after UTDeck checked
`xwayland-0003` (`stage6-port-items-for-giuliac-ut.md`, P7, "Checked in UTDeck: the opaque fix"). With
0003 an opaque (depth-24) X11 game is never flipped: Present copies its frame into the window, then
glamor copies the window into an `RGBX_8888` window buffer, two GPU copies per frame where a flip needs
none. C: Lomiri draws an opaque window without blending, so the client's own `BGRA_8888` buffer can be
handed to Lomiri again, whatever its alpha byte holds.

**Read first, in the sources the port builds:**
- **qtmir needs no change.** It asks Mir's buffer for its format (`miral::GLBuffer::has_alpha_channel()`:
  alpha only for `mir_pixel_format_abgr_8888` and `argb_8888`) and gives that to Qt as the texture's
  `hasAlphaChannel()`. Qt's image node blends only a texture with alpha. So a buffer that reports a
  format without alpha is already drawn without blending.
- **Mir drops the opaque region.** `WlSurface::set_opaque_region()` is empty ("This isn't essential, but
  could enable optimizations"). For a hardware buffer, the Android platform makes a new
  `WaylandTexBuffer` at each commit, with its own `GL_TEXTURE_2D` texture, and reports its format from
  libhybris' answer: ARGB for `BGRA_8888` and `RGBA_8888`, ARGB too for "external" (any other format).
- **Xwayland sends an opaque region only in rootful mode**, for its root surface
  (`xwl_create_root_surface()`), never for rootless windows such as `:0`'s.

**`mir1-0002`** (`tools/mir1/`): the surface keeps its opaque region (pending until commit, as the input
region). A hardware buffer that one of the region's rectangles covers entirely is wrapped at commit:
- it reports its format without alpha (`XRGB_8888` or `XBGR_8888`), so qtmir has Qt draw it without
  blending;
- its texture samples alpha as 1 (`GL_TEXTURE_SWIZZLE_A` set to `GL_ONE`, OpenGL ES 3.0, once per
  buffer at its first bind). Without it, the undefined alpha would still be written into Lomiri's
  framebuffer and would show wherever Lomiri draws the window into a layer of its own or fades it;
- everything else is the wrapped buffer's (id, size, texture, shader, layout, the bind that sends the
  frame callbacks, the release).

Mir logs once, at the first such buffer drawn, whether the context could swizzle ("Opaque Wayland
buffers: alpha sampled as 1 (OpenGL ES 3.2 ...)" on the Ace 5). Shared-memory buffers are not
wrapped (their formats are exact), nor buffers the region does not cover. The build has the packaged
library's 481 exported symbols and needed libraries.

**`xwayland-0004`** (`tools/xwayland/`, on top of 0003):
- each rootless depth-24 window gets an opaque region of its whole size, set just before a buffer is
  attached (window buffers and Present's flips), and sent again only when the window's size changes;
- the hybris backend's `check_flip` is gone, so Present flips a depth-24 client buffer again, as it
  always did depth-32 ones;
- window buffers of depth-24 windows stay `RGBX_8888`. They cost the same as `BGRA_8888` and stay
  opaque even with a compositor that ignores the region.

The Xwayland needs the Mir: with the packaged Mir a flipped depth-24 buffer would be blended again.
Both are in the overlay together.

**What a frame costs now** (a depth-24 window; depth 32 as before):

| How the client draws | With `xwayland-0003` | With `xwayland-0004` and `mir1-0002` |
| --- | --- | --- |
| Present, a buffer of the window's size (a GPU game's swapchain) | 2 GPU copies | **none (a flip)** |
| Present, a buffer of another size | 2 GPU copies | 2 GPU copies (Present has to copy) |
| Core drawing or `CopyArea` into the window | 1 GPU copy (window to window buffer) | 1 GPU copy, the same |

**Live test** (`opaque-region-test.sh`: the new Mir and Xwayland bind-mounted from a tmpfs over image
`3f6be1ed...`'s, Lomiri restarted; the maintainer's OK each time). The phone stayed in phone mode
after Lomiri's restart, so every run is in phone mode, the window full screen at 1264x2652.
`xwayland-dri3-probe.py --opaque` now also counts Present's CompleteNotify events by mode, presents two
buffers in turn as a swapchain does, and (after the first run) sizes them to the window:

| Run | What the probe did | Present's report | The maintainer's screenshot |
| --- | --- | --- | --- |
| 1 | 600x400 buffers in the 1264x2652 window, presented 30 s | 60 of 60 copied (reported as "skip") | the window black at the points read (the stripes only in its top 600x400) |
| 2 | buffers of the window's size, presented 30 s | **60 of 60 flipped** | red, green, blue, white exactly (255, 0, 0 and so on) |
| 3 | the same, `CopyArea` for 15 s, then presented | **30 of 30 flipped** | taken in the copied half: the same exact colours |

The buffers have alpha 0x33. Blended, they would show the wallpaper (the earlier section's "today's
image" column). No GPU page fault. The DRI3 probe gave the same results as before (4000/4000 both
ways, the three bad buffers refused). Two things learned on the way:
- **Xwayland reports a copy as "skip".** After copying it clears the presentation's pixmap and reports
  it one frame later; Present's core then calls a presentation without a pixmap skipped. Only "flip"
  is unambiguous.
- **Lomiri's screenshots are opaque everywhere**, the earlier blended ones included, so a screenshot
  shows blending (the colours) but not the alpha written into the framebuffer. The swizzle is read from
  Mir's line.

**Not yet:** windowed mode; a real X11 game (`vkcube` under FEX, then Desk Job) with the GPU's numbers;
an image. Wayland programs that set an opaque region covering their buffers are now drawn without
blending too. Which ones do (Wine's driver, SDL, Mesa's Vulkan Wayland code) is not checked; for any
that do it is right by the protocol (the region promises opaque pixels).

### Items 19 and 20: a landscape X screen (2026-12-02, asked from UTDeck)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P7, "Asked from UTDeck: a landscape X
screen"). Aperture Desk Job, the first real X11 game, ran sideways in a landscape window (2780x1192)
on a portrait X screen (1264x2780). Its resolution list offered only portrait sizes, its default drew
2780 rows into 1192-row images (GPU write faults in the game's own context), its window never went
fullscreen (Lomiri's top bar stayed), and touches past x=1264 were cut off.

**Read first:**
- **Lomiri turns only inside its own scene.** `OrientedShell.qml` and `Shell.qml` rotate the whole
  shell in QML, and app windows get landscape sizes. Mir's output stays as the panel is: 1264x2780,
  and `wl_output`'s transform is always normal (`output_manager.cpp`: "TODO: send correct output
  transform"). A surface's orientation angle (`MirSurface::setOrientationAngle()`, passed on to Mir)
  is 0 for every app except those marked `rotatesWindowContents`, so it says nothing either. The
  shell's angle (`shell.orientationAngle`) is not published outside QML.
- **Xwayland already follows its outputs.** A changed `wl_output` mode or xdg-output logical size,
  followed by `wl_output.done`, resizes the X screen and rebuilds RandR's modes. Its emulated modes
  (the list of smaller sizes) need `wp_viewporter`, which Mir 1.8.3 does not offer, so there is one
  RandR mode, the output's own (on the image: 1264x2780; UTDeck's 720x480 came from elsewhere).
- **Mir's X11 window manager** advertises `_NET_WM_STATE_FULLSCREEN`, but Desk Job never asks: it
  makes a borderless window of the desktop's size, which desktop window managers treat as
  fullscreen.
- **A game reads the desktop size before its window exists**, so the screen's shape cannot be judged
  from the game's window.

The maintainer chose to follow Lomiri's own orientation (over "always landscape" and over a guess
from the focused window's shape). Three patches, built and checked as before:

- **Lomiri, `patches/lomiri/0002`** (applied by `build-rootfs.sh` to `Shell.qml`, as `0001` to the
  greeter): a `Binding` writes `shell.orientationAngle` to qtmir's `Mir.shellOrientationAngle`, for
  the phone's own screen's shell only.
- **qtmir, `qtmir-0004`** (in `libqt5mir1server.so.1`): the `Mir` object's `shellOrientationAngle`
  property passes each change to Mir's `mir_xwayland_set_shell_orientation()`, looked up with
  `dlsym` (with another Mir it changes nothing, with a warning once). The value is kept in the
  `.cpp`, so the class's layout stays as UBports'. While the angle is 90 or 270, the window policy
  also turns a portrait area for a fullscreen window, in `place_new_window()` and in
  `confirm_placement_on_display()`. MirAL places a fullscreen window on its output's area, and
  Lomiri resizes a window only when the size it wants changes, which it does not for a window that
  is fullscreen from its start: such a window kept 1264x2780 in a landscape shell. The library has
  the packaged one's 1184 exported symbols plus the property's two accessors. The QML plugin, built
  from the same tree, differs from the earlier one only in its build ID (the header's line numbers
  moved in the debug information it is taken from).
- **Mir, `mir1-0003`** (in `libmir1server.so.53`):
  - Mir marks the Wayland client that is Xwayland, where it creates it and before Xwayland binds
    any output. While Lomiri's angle is 90 or 270, that client alone is told that each portrait
    output is turned: modes and physical size swapped, transform normal, in `wl_output` and in
    xdg-output's logical size (Mir's xdg-output objects are now tracked, so they can be updated).
    On each change both are sent again, `wl_output.done` last. Every other client sees the outputs
    as before.
  - `mir_xwayland_set_shell_orientation(int angle)`: a C function under its own version node
    (`MIR_SERVER_GIULIAC_1`), logged once per change ("Xwayland's outputs: turned to landscape
    (Lomiri's angle 270)").
  - A managed X11 window covering the whole X screen (at its top left, at least its size) when it
    maps, or asking for that later, is made fullscreen; one made fullscreen this way that later asks
    for less is restored. The state is requested right after the window's surface is created, as a
    client's `_NET_WM_STATE` request is, not given at creation (see the faults below).
  - The library has the packaged one's 481 exported symbols plus the function and its version node
    (`build.sh` now expects exactly those additions); the compiler warnings stayed at 74.
- **Xwayland:** unchanged.

**Live test** (`tools/phone-debug/landscape-screen-test.sh`: the three files bind-mounted from a
tmpfs over image `67923212...`'s, Lomiri restarted; the maintainer's OK each time).
`tools/phone-debug/x11-screen-probe.py` reads the X screen and RandR, watches the screen's size,
and maps a borderless screen-sized window (or, with `netwm`, a 1280x720 window that asks for
fullscreen after mapping, as SDL does; with `prestate`, one that says fullscreen before mapping):

| | Before (the image) | With the patches |
| --- | --- | --- |
| The X screen, phone sideways | 1264x2780, one RandR mode 1264x2780 | 2780x1264, one mode 2780x1264 |
| Turning the phone, 30 s | | follows each turn (six in 19 s), with Mir's line each time |
| Borderless screen-sized window, sideways | not fullscreen (UTDeck: 2780x1192 under the bar) | fullscreen at 2780x1264, no bar; taps on every edge and corner arrive, out to x=2749 and y=1227 |
| 1280x720 window asking for fullscreen (`netwm`) | 2780x1264 fullscreen | 2780x1264 fullscreen |

**Found on the way, 1: GPU read faults in Lomiri when the first X11 window is fullscreen at
creation.** With Mir's rule giving the state at creation, the first window of a new Xwayland made
Lomiri's GPU read a client buffer it had already freed: 10 read faults each time ("premature free",
an `egl_image` of the window's buffer size, freed by Lomiri), at the window's first frame, no crash.
The runs:

| Run | The first X11 window becomes fullscreen | Files | GPU faults |
| --- | --- | --- | --- |
| 22:04, 22:09 | at creation (Mir's first rule) | test | 10 each |
| A | after mapping, asking with `_NET_WM_STATE` | the image's | 0 |
| B | after mapping, asking with `_NET_WM_STATE` | test | 0 |
| D | Mir's rule, requested right after creation | test (final) | 0 |
| E | `_NET_WM_STATE` set before mapping (see 2) | test (final) | 0 |

Windows made fullscreen while Xwayland was already running never faulted (three runs). So the rule
now requests fullscreen right after creation, the path that never faulted. The cause, most likely a
client buffer released while Lomiri's frame still samples it, is not found; it lies in Lomiri's or
Mir's handling of a window that is fullscreen from its start.

**Found on the way, 2: Mir 1.8.3 drops a fullscreen state set before mapping.** A window whose
`_NET_WM_STATE` says FULLSCREEN when it maps (as SDL2 creates a window that starts fullscreen) came
up restored at 2780x1192 under the bar, and Mir cleared its `_NET_WM_STATE`. A game's fullscreen
window is normally the screen's size, which Mir's rule now covers; a smaller one stays windowed. Fixed
the same day with P14 (`mir1-0004`, next section).

The phone kept the test files bind-mounted after the test (until the next boot). In image
`d06696b4...` the same day. **Not yet:** Desk Job itself (its resolution list, its default,
fullscreen, touch).

### Items 19 and 20: P14, an X11 game's fullscreen undone at its start (2026-12-02)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P14). On image `d06696b4...`, Aperture Desk
Job (borderless "fullscreen", `coop_fullscreen` 1) came up fullscreen in one start out of five; in the
others its window was restored under Lomiri's top bar (2780x1192) while the game drew 2780x1264, past
its images' end. UTDeck traced it from the X side (the game asks for fullscreen 2 ms after mapping,
`_NET_WM_STATE` cleared 35 ms later) and read the cause in Lomiri's `Stage.qml`: when a window is first
drawn, Lomiri applies the app's saved state unless the window already reads fullscreen there, and the
game's state reaches Lomiri's window through a queued signal.

**Reproducing it (ask 3).** `tools/phone-debug/x11-screen-probe.py` got a `game` mode (a borderless
screen-sized window asking for fullscreen 2 ms after mapping) and a `delay=MS` option. It stayed
fullscreen 10 times in 10, alone and inside UTDeck's app (`DESKTOP_FILE_HINT`, as `utdeck-linux` sets
it): Mir's screen-sized rule (`mir1-0003`) made it fullscreen before Lomiri's first frame each time. So
the maintainer started Desk Job itself while `tools/phone-debug/x11-window-watch.py` (new, read only,
after UTDeck's `xevents.py`: top-level windows' creation, mapping, configures, `_NET_WM_STATE` requests
and changes, in milliseconds) recorded. The first start failed as UTDeck saw:

```
.570 create 0x600036 2780x1264+0+0
.576 map
.579 client message _NET_WM_STATE add FULLSCREEN
.580 _NET_WM_STATE: FULLSCREEN
.606 configure 2780x1264+-758+506        (the surface created restored, centred on the portrait output)
.608 _NET_WM_STATE: none                 (cleared by Mir, before Lomiri's first frame)
.611 configure 2780x1192+0+0             (restored, under the bar)
```

**The cause is in Mir.** `XWaylandSurface::attach_wl_surface()` (Mir's X11 window manager, run when a
window's Wayland surface appears) copies the window's state at its start, then waits for the X replies
it asked for (about 25 ms here). The game's request came in that wait: it was cached and written to
`_NET_WM_STATE` (.580), but found no surface to apply to. The surface was then created from the old
copy (.606), and that copy was written back over the property (.608). Lomiri never had a fullscreen to
keep, which is why it logged no "Initial window state is fullscreen" in the failing starts. A start
works when the request arrives before the copy. `map()` had a sibling: it wrote the cached state to
`_NET_WM_STATE` without reading what the client had set there before mapping, so a window that asked
for fullscreen that way came up restored ("Found 2" in the previous section).

**`mir1-0004`** (`tools/mir1/`): the state applied once the surface exists is the latest the client
asked for, and nothing older is written back; `map()` reads the client's `_NET_WM_STATE` first (EWMH
defines it as the request for the window's first state). The surface is always created without
fullscreen, and fullscreen requested right after, as `mir1-0003` does for its screen-sized rule (see
"Found 1" in the previous section). The library: the packaged one's exports plus `mir1-0003`'s, the
compiler warnings at 74.

**`qtmir-0005`** (`tools/qtmir/`, UTDeck's ask 1): with Mir fixed, the window turns fullscreen right
after its creation, and UTDeck's race then did happen: Lomiri asked for its saved "restored" state at
the window's first frame, every start. qtmir's policy sees both in order (`advise_state_change()` for
the client's own change, `requestState()` for the shell's), so the shell's first state request for a
window no longer undoes a fullscreen its client set itself, and Lomiri's window is told the state it
keeps ("keeping the fullscreen the client of ... asked for over the shell's first state"). In the first
test of this, Lomiri, still taking the window for restored, also sized it to 2780x1192 for 36-50 ms
until it learned the state; in one start Desk Job made its swapchain in that time and drew its 1264
rows into 1192-row images while playing (79 GPU write faults in its own context in a minute, one in
Lomiri's, its picture otherwise right). So for a second after that request, the shell's resizes of the
window to another size are not applied either ("keeping the fullscreen size ..."). Later requests of
the shell (minimizing, restoring, rotation) are applied as before. The records live in qtmir's `.cpp`:
`/usr/bin/lomiri` and Lomiri's `WindowManager` plugin link the library too and share
`ExtraWindowInfo`'s layout. Exports as `qtmir-0004`'s (an `unordered_map` index operator would have
exported `std::piecewise_construct`; `insert()` instead).

**Live test** (`tools/phone-debug/fullscreen-start-test.sh`: both libraries bind-mounted over image
`d06696b4...`'s, Lomiri restarted; the maintainer starting Desk Job from UTDeck, held sideways):

| | Image `d06696b4...` | `mir1-0004` with the first `qtmir-0005` | with the final `qtmir-0005` |
| --- | --- | --- | --- |
| Desk Job fullscreen at start | 1 in 5 (UTDeck); the watched start failed | 3 of 3 | 3 of 3 |
| `_NET_WM_STATE` | cleared at the surface's creation | kept | kept |
| Size on the way | 2780x1192 under the bar | a 36-50 ms dip to 2780x1192 | 2780x1264 throughout |
| GPU faults | the game, continuously (197 in under 2 minutes) | 1 per start in the game; in the start whose swapchain fell in the dip, 79 more in a minute of play (and 1 in Lomiri) | none, 3 starts played into the level |
| Seen | top bar, wrong size | fullscreen | fullscreen, picture right |

A window that sets `_NET_WM_STATE` FULLSCREEN before mapping (the probe's `prestate`) now comes up
fullscreen at 2780x1264 too. UTDeck's ask 2 (Mir restoring fullscreen after the shell) is not needed.
In image `5006d032...` the same day.

### Items 19 and 20: Morph closing at its first page (2026-12-03)

Morph (Qt 6 WebEngine 6.10.2, Chromium 140) showed its home page for a moment and closed, every start
(10 of 10 on image `5006d032...`). It last worked on 2026-12-01, before Xwayland had DRI3. Chromium
stopped itself on purpose (`skia_output_surface_impl.cc:1272`, exit by SIGTRAP): it could not make a
Skia surface in BGRA (`color_type=6`, no GL format for it).

**Cause: `c761e81`, image `612d5204...`.** Lomiri gives every app `DISPLAY=:0`, as it did before, and
Chromium inside Qt WebEngine opens that display at start whatever Qt's platform plugin is. Qt WebEngine
then picks its X11 pixmap path (`NativePixmapSupportType::kX11Pixmap`) when the X server has both DRI3
and GLX (`NativePixmapEGLX11Binding::CanImportNativeGLXPixmap()`). Ubuntu's Xwayland ran with `-shm`
and had no DRI3, so Chromium fell through to UBports' own path: GPU buffers allocated with gralloc and
read through `EGL_ANDROID_image_native_buffer` ("Using EGL_ANDROID_image_native_buffer path (libhybris
gralloc)"). The port's Xwayland offers DRI3 for X11 games, so Chromium took the X11 path, which asks for
BGRA and needs the EGL driver to read X pixmaps; the Android driver does neither. Nothing in Mir, qtmir
or Lomiri took part.

Live (session environment changed in memory only, then restored; Morph started from ssh, with
`qt.webengine.compositor` logging):

| | `DISPLAY=:0` (as shipped) | no `DISPLAY` |
| --- | --- | --- |
| Native pixmap type | `X11Pixmap` | `None` |
| Buffers | (none: abort) | RGBA_8888, gralloc, read as `EGL_NATIVE_BUFFER_ANDROID` |
| Morph | closed after the first frame | runs, loads and scrolls |

**Fix: `patches/lxc-android-config/0001`**, applied by `build-rootfs.sh` to lxc-android-config's
`/etc/profile.d/qtwebengine-gpu.sh` (the file that sets `QTWEBENGINE_CHROMIUM_FLAGS`; `lightdm-session`
reads `/etc/profile`, which reads `profile.d`, and the session's environment comes from it). It adds
`--display=none`, Chromium's switch for the X display to open. "none" is no display name, so the
connection fails the way it does with no `DISPLAY` (Chromium logs "X connection error received." and
goes on) and the gralloc path is kept. Only Qt WebEngine reads that variable: X11 programs keep
`DISPLAY` and DRI3. A second file in `profile.d` would have depended on the order bash's glob sorts in
under the session's locale, so the packaged file is patched instead, without fuzz. Rejected: taking
`DISPLAY` from the session (X11 apps started from Lomiri need it), Xwayland without DRI3 or GLX (UTDeck's
GPU path), `QTWEBENGINE_FORCE_USE_GBM=0` (a debugging switch that turns off more than the X11 path).

Live (the patched flags set in the session's environment in memory, `DISPLAY` kept at `:0`, then
restored): Morph "Native Pixmap Support Type: None", RGBA gralloc buffers, pages loaded and scrolled
(the maintainer); Notes' note page (Qt 5 WebEngine, `import QtWebEngine 1.7`) worked before and with
the flag; no abort, no crash, no GPU fault.

**Morph's smoothness, measured on the way** (Chromium's remote debugging on `127.0.0.1:9222` through an
ssh tunnel, a long local test page, six touch flings, a Chromium trace; Qt's render-loop log):

- Chromium is nearly idle: about 0.8 ms of the page's main thread and 0.4 ms of drawing and swapping
  per frame; GPU rasterization and compositing on (ANGLE on the Adreno's GLES driver). All 624 frame
  intervals 16.7 ms, none late.
- Chromium paces itself with a free-running 60 Hz timer (`DelayBasedBeginFrameSource`, 16666 us), not
  the panel's vsync. Morph's Qt 6 also takes the panel for 60 Hz ("Animation Driver: using vsync: 16.67
  ms"): Morph loads the packaged Qt 6 `ubuntumirclient` plugin (`qtubuntu-qt6`), and the refresh rate
  fix of item 3 went into the Qt 5 one only. Qt WebEngine passes Qt's rate on to Chromium as the
  display's frequency (`desktop_screen_qt.cpp`); whether that reaches Chromium's timer is not known.
- Morph's window shows those frames on the panel's 120 Hz vsync, and the two clocks drift. Of 307
  frame gaps during the flings, 170 were 2 refresh periods (8.33 ms each), 71 were 1, 61 were 3 and 5
  were 4. The motion judders though nothing counts as dropped.
- Video is decoded in software only (FFmpeg, libvpx, dav1d; `video_decode: disabled_software`), and
  keeps up: 1080p60 H.264 1 frame dropped of 662, VP9 and AV1 0 of 720, 4K60 VP9 3 of 720 (about one
  core of decoding, a quarter core of Chromium's GPU thread copying frames). The phone's decoder
  (`msm_vidc`, `/dev/video32`) is not used.
- So a faster Chromium would not help; Chromium's frames started by Qt Quick's own frame loop would
  (a change in Qt WebEngine's `src/core`, so a rebuild of UBports' package, Chromium included). Before
  that: the Qt 6 plugin with item 3's patch, which also gives Morph's own animations their real speed.
- Found: DevTools' `Input.synthesizeScrollGesture` crashed Morph (SIGSEGV); touch events sent through
  `Input.dispatchTouchEvent` did not.

### Items 19 and 20: Morph's Qt 6 plugin at the panel's refresh rate (2026-12-03)

The Qt 6 `ubuntumirclient` plugin (`qtubuntu-qt6`, the platform plugin Qt 6 apps such as Morph load)
comes from the same source package as the Qt 5 one (`qtubuntu-gles` 0.66, commit `b4f0209`), so it
had item 3's two bugs: no `refreshRate()` override (Qt's base class answers 60) and change signals
never sent. Item 3's patch applies to it unchanged; `QPlatformScreen::refreshRate()` is the same in
Qt 6.

Build: `tools/qtubuntu/build.sh` now builds both plugins from the one patched tree, the Qt 6 one with
CMake as `debian/rules` does (`-DPLATFORM_API_TOUCH=ON`, Debian's compiler flags for arm64 from
`dpkg-buildflags`, taken in the source tree so the recorded source paths are `./src/...` as in the
package). A Qt 6 cross build runs this computer's Qt tools (moc and the others: `QT_HOST_PATH`), so
`tools/qtubuntu/Dockerfile` also uses UBports' repository for amd64, for the same Qt 6.10.2 build
(`+dfsg-14`, 2026-06-08) as arm64 and the phone; the Qt 6 content hub library is unpacked without its
dependencies like the Qt 5 one. Output:
`overlay/system/usr/lib/aarch64-linux-gnu/qt6/plugins/platforms/libqpa-ubuntumirclient.so`, sha256
`677ac933...`, the same from two builds in different directories. The Qt 5 plugin from the changed
image is still `a4c48278...`. Against the packaged Qt 6 plugin (`433aff7e...`): the same 15 libraries,
the same Qt symbol versions (`Qt_6.10`, `Qt_6_PRIVATE_API`), a byte-identical Qt plugin metadata note,
and `QPlatformScreen::refreshRate()` no longer imported (the override is used).

Both plugins use Qt's private interfaces, which change with every Qt release, so
`tools/build-rootfs.sh` now stops if the root filesystem's packaged plugins are not the ones these
were built beside (Qt 5 `af0545ba...`, Qt 6 `433aff7e...`), as it does for qtmir, Mir and Xwayland.

Live (2026-12-03, the panel at 120 Hz; Morph opened on the scroll test page with Chromium's remote
debugging through `adb forward`, six touch flings, Qt's render-loop log; the session's environment
restored and compared after each launch):

- First through `QT_PLUGIN_PATH` pointing to a tmpfs copy, as item 3's test. Morph did not load it:
  its AppArmor profile (`/etc/apparmor.d/usr.bin.morph-browser`) maps code only from `/usr/lib/**`,
  `/lib/**` and the Android library paths ("apparmor="DENIED" operation="file_mmap"
  profile="morph-browser" name="/tmp/.../libqpa-ubuntumirclient.so""). Qt then fell back to `xcb` on
  `:0`, where Chromium's EGL does not start ("ANGLE Display::initialize error 12289: Invalid visual ID
  requested"). Item 3's test app was not confined, so it never met this.
- Then the tmpfs copy bind-mounted over the installed plugin for one launch (Morph mapped the tmpfs
  file: device `00:20`, not the root's `07:00`). A plain `umount` refused while Morph had the file
  mapped ("target is busy"), so it was detached with `umount -l`: the path showed the packaged plugin
  again at once, Morph kept its copy until it closed.

| Plugin | Qt's animation step | Chromium's BeginFrame interval | Page's `requestAnimationFrame` | Morph's frame gaps in 120 Hz periods (1, 2, 3, 4, 5) |
| --- | --- | --- | --- | --- |
| packaged | "using vsync: 16.67 ms" | 16666 us | 60.0 a second (624 intervals, all 16.7 ms) | 87, 246, 38, 5, 2 |
| patched | "using vsync: **8.33 ms**" | 16666 us | 60.0 a second (623 intervals, all 16.7 ms) | 88, 221, 44, 7, 0 |

So the plugin works in Morph: its Qt side now takes the panel's 120 Hz. With the packaged plugin, Qt
Quick's own animations in Qt 6 apps (Morph's tab and menu animations, not the page) step 16.67 ms per
8.33 ms frame, which item 3 measured in Qt 5 as twice the real speed; not measured in Morph. The rate
does not reach Chromium's frame timer: Qt WebEngine's display frequency does not set it here, and
Chromium stays on its free-running 60 Hz timer. Scrolling is unchanged, the same judder from the two
clocks. Fixing that is still the Qt WebEngine change of the section above (Chromium's frames started
by Qt Quick's frame loop).

### Items 19 and 20: Qt WebEngine rebuilt, Chromium's frames at the panel's rate (2026-12-03)

Where the 60 Hz comes from (Qt WebEngine 6.11.2's source): each web view has its own Chromium
compositor (`RenderWidgetHostViewQt::m_uiCompositor`, a `ui::Compositor`) with its own display, paced
by a synthetic timer (viz's `DelayBasedBeginFrameSource`, made in `RootCompositorFrameSinkImpl`). The
timer takes its rate from vsync parameters (`SetDisplayVSyncParameters`), which on Linux come from the
display's output surface. Qt WebEngine's output device (`NativeSkiaOutputDevice`) hands its frames to
Qt Quick and reports each swap with no interval and no vsync flag, so nothing ever sets the rate and the
timer keeps Chromium's default, 60 Hz. UBports' patch 0002 passes `QScreen` changes to Chromium's
display list, which is not the timer. Qt's frame loop is never involved.

Change (`tools/qtwebengine/qtwebengine-0001-Run-Chromium-s-frame-timer-at-the-screen-s-refresh-rate.patch`):
`RenderWidgetHostViewQt::updateScreenInfo()` gives the view's compositor the window's screen rate
(`QScreen::refreshRate()`, 120 here since the Qt 6 plugin of the section above) as its vsync interval,
and the Qt Quick item calls it again when the window's screen, or that screen's rate, changes (a switch
in System Settings). Only the rate is set, not the timer's phase: Qt only draws when a Chromium frame
arrives, so Qt's swap times include Chromium's own delay, and a timer started from them would feed back
on itself. The classes other libraries see (`RenderWidgetHostViewQtDelegateItem`,
`RenderWidgetHostViewQtDelegateClient`, exported) keep their layout; the view class is the core
library's own.

Source and build (`tools/qtwebengine/build.sh`, `tools/qtwebengine/Dockerfile`): the source the
installed package (`libqt6webenginecore6` `6.11.2+dfsg-3ubports1~ut24.04.2`, 2026-10-24) was built from:
Debian's `qt6-webengine_6.11.2+dfsg.orig.tar.xz` (sha256 `060cb7ba...`, the one in Debian's `.dsc`),
UBports' packaging at `bfdd4f6` and its 23 patches (all with no fuzz), then ours. Cross-built for
arm64 in Docker against the UBports 24.04-2.x libraries and Qt 6.10.2 (the same versions as the phone),
with `debian/rules`' preparation and configure options. What it took:

- The amd64 Qt tools and CMake files (`QT_HOST_PATH`), and gn built for this computer from the same
  tree; Chromium builds its other tools for this computer (and V8's snapshot builder for arm64 code)
  itself.
- pkg-config: Qt drops it in a cross build unless `PKG_CONFIG_LIBDIR` is set, and its own Snappy lookup
  searched for pkg-config again and lost the toolchain file's setting, so this toolchain file
  (`tools/qtwebengine/aarch64.cmake`) has no pkg-config line and pkg-config comes from `$PKG_CONFIG`.
- The tools Chromium builds for this computer use this computer's copies of the system libraries (ICU,
  NSS and others). NSS, NSPR and libevent's `-dev` packages cannot be installed for both
  architectures, so the image gives this computer's pkg-config small `.pc` files of its own for them.
- Qt picks an "embedded" build when cross-compiling, which drops printing and PDF, WebRTC and
  extensions, so the library's interface would not match the installed Qt WebEngine Quick and Widgets
  libraries; it is turned off. The feature set then matches the package's (read from its `-dev`
  packages' configuration headers) except two: no V8 context snapshot (making it runs an arm64
  program; V8's startup snapshot is built into the library instead, and the installed
  `v8_context_snapshot.bin` is not read) and no LTO (`debian/rules` asks for it; it changes no
  interface).
- UBports' `video_capture_device_hybris.cc` uses `camera_compatibility_layer_capabilities.h` without
  including it, and built only when another file brought it in first in the same jumbo unit (Chromium
  compiles files in groups). Here the group started with it, so the build stopped:
  `tools/qtwebengine/qtwebengine-0002-media-include-the-hybris-camera-header-the-capture-device-uses.patch`
  adds the include.

The `WebEngineCore` target builds in about 25 minutes on 56 cores (after a configure of under a
minute). The stripped library (`out/qtwebengine/libQt6WebEngineCore.so.6.10.2`, sha256 `117d855c...`,
184.9 MB against the package's 184.5 MB, the V8 snapshot inside) against the installed one
(`b0ba2bcc...`): the same SONAME and libraries; the same 1909 exported symbols with the same versions;
two new imports from Qt Gui (`QWindow::screenChanged` and `QWindow`'s meta-object, the patch's); the
four resource packs it makes byte-identical to the installed ones. It is over GitHub's 100 MB limit
for a file, so it is not in `overlay/`. A second build from nothing by `tools/qtwebengine/build.sh`
(in another directory) gave a library of the same size, sections and exported symbols, but not
bit-identical (`1dcbbd06...`): about 28 KB differ, almost all in Qt's generated meta-object code
(moc output) and the tables laid out after it, the order Qt's generated files were built in; the
image uses the build tested on the phone.

Live (2026-12-03, the panel at 120 Hz, the image with the Qt 6 plugin; Morph on the scroll test page,
six touch flings through Chromium's remote debugging, Qt's render-loop log; the session's environment
restored and compared after each launch; the new library a tmpfs copy bind-mounted over the installed
one while that Morph ran, Morph and its three `QtWebEngineProcess` children mapping it from tmpfs,
device `00:20`; then Morph closed, the mount removed, the installed file back, `b0ba2bcc...`):

| Library | Chromium's BeginFrame interval | Page's `requestAnimationFrame` | Chromium's frame gaps in 120 Hz periods (1, 2, 3, 4, 5) | Qt's frame gaps during the flings, 1 period |
| --- | --- | --- | --- | --- |
| installed | 16666 us | 60.0 a second (623 intervals, all 16.7 ms) | 66, 180, 63, 5, 1 | 185 of 451 (median 14.8 ms) |
| rebuilt | **8333 us** | **120.0 a second** (1102 intervals, 8.3 to 8.5 ms) | **807, 9**, 0, 0, 0 | **931 of 952** (median 8.3 ms) |

Qt's swaps took 7 to 8 ms (each waits for the panel's vsync), so each Qt frame is one refresh. No
abort, no Chromium `FATAL`, no GPU fault. Chromium's draw and swap took 0.25 ms (median) per frame. The
same scripted flings scrolled 7927 px instead of 3904: each scripted touch event returns when the next
frame is out, so at 120 Hz the script's finger moved faster and its flings started faster; it says
nothing about scrolling physics.

So Morph's pages now scroll and animate at the panel's 120 Hz, one Chromium frame per refresh.

Into the image (the maintainer's decision, 2026-12-03): built on this computer, not kept in git.
`tools/build-rootfs.sh` takes `out/qtwebengine/libQt6WebEngineCore.so.6.10.2` (stopping with "run
tools/qtwebengine/build.sh" when it is missing) and stops if the root filesystem's packaged library is
not `b0ba2bcc...`, the build the patches and the installed resource packs belong to.

### Items 19 and 20: P15, lower resolutions for X11 games (2026-12-03)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P15). Aperture Desk Job (x86-64 Linux, Vulkan,
X11) is held by the GPU at the landscape X screen's full 2780x1264: the GPU at its top clock, 97 to
99 % busy, 30 fps, 22 in heavier scenes. A Windows game can run at a smaller size of the screen's shape
(UTDeck's Wine scales it); an X11 game's resolution list had one entry, the screen's own size.

**Why.** A game changes resolution by asking RandR (or XF86VidMode) for a smaller mode, then sizing its
fullscreen window to it. Xwayland fakes the mode for that game alone (an *emulated mode*: the game is
told the screen is that size) and shows the window stretched to the output through a `wp_viewport` (a
Wayland extension that shows a surface at another size than its buffer's). Mir 1.8.3 has no
`wp_viewporter`, so Xwayland offered no mode but the output's. Its fake modes are also all 4:3, 16:10
or 16:9, none of a 2.2:1 phone's shape.

**What UTDeck's ask left out: Mir's X11 window manager.** UTDeck asked for Xwayland alone ("Mir and
qtmir stay as they are"). But the game's window has to take the mode's size, and Mir gives a fullscreen
window the output's size; `mir1-0003`'s rule even restores a window made fullscreen for covering the
screen as soon as it asks for less. Desktop window managers (Mutter, KWin) read
`_XWAYLAND_RANDR_EMU_MONITOR_RECTS`, a property Xwayland puts on the game's top-level windows while it
uses an emulated mode (x, y, width and height of the mode on each output), and give a fullscreen
window that size. So Mir changes too; qtmir and Lomiri do not.

**`xwayland-0005`** (`tools/xwayland/`), UTDeck's steps in order:
1. **Modes of the screen's shape**, ahead of the fake ones: the heights 540, 720, 864 and 900, each as
   wide as the output's shape makes it, rounded down to a multiple of 8, smaller than the output:
   1184x540, 1576x720, 1896x864 and 1976x900 on 2780x1264; on a portrait output the same sizes turned.
   The fake modes that fit stay. 36 modes in all on the Ace 5.
2. **Xwayland scales.** Without `wp_viewporter` and with glamor, emulation is on. A window that matches
   its client's emulated mode (upstream's own test: at the output's position, of the mode's size) is
   marked scaled instead of getting a viewport. Its buffers for the compositor are the output's size,
   filled once with opaque black. Each frame, the window's pixmap is drawn into one of them with
   RENDER's Composite (a scale transform, a bilinear filter, its edges padded): one GPU pass. The
   surface keeps the output's size, so Lomiri sees no change. The buffers are reused only once Lomiri
   releases them, as the window's own.
3. **Shape kept.** The picture is fitted and centred, with black bars; a mode within 1 % of the
   output's shape fills it (the four shaped modes do: 1576x720 is 0.5 % narrower than the screen).
4. **No flip while scaled.** Present copies the game's buffer into the window, which is then scaled. At
   the output's own mode, flips and the opaque-buffer path work as before. The buffers of a depth-24
   window are `RGBX_8888` as before, and its opaque region covers the whole buffer.
5. **Pointer and touch scaled.** Surface positions are mapped to the window (upstream scaled the pointer
   for a viewport, but not touch); a position on a bar goes to the nearest edge.
6. **Damage**: the whole buffer at each attach.

A scaled window also follows its output's changes (a turn of the phone). And since Mir does not
reparent windows, a top-level window made after its client changed the mode now gets the property at
once (upstream sets it only at the mode change, or on a window manager's frame window).

**`mir1-0005`** (`tools/mir1/`): Mir reads `_XWAYLAND_RANDR_EMU_MONITOR_RECTS` when it changes and at
mapping. A fullscreen window's X window gets the emulated mode's rectangle when its client has one at
the window's position: at every resize and state change of the surface, at the client's configure
requests, and when the property changes. The surface itself keeps the output's size. A window asking
for the whole emulated mode counts as covering the screen, so it is made or kept fullscreen. When the
property goes (the game back at the output's mode), the window gets the surface's size again. The
library has the same exports as before (the packaged library's and `mir1-0003`'s, 483) and the same
needed libraries.

**Live test** (`tools/phone-debug/xwayland-modes-test.sh`: both files bind-mounted over image
`70992933...`'s from a tmpfs, Lomiri restarted, the maintainer's OK; held sideways). The client,
`tools/phone-debug/x11-mode-test.py` (new), does what SDL2 does: a borderless screen-sized window made
fullscreen, then RandR's `SetCrtcConfig` to the mode, the window sized to it and fullscreen asked
again. It draws stripes, a white frame on its edges and yellow corner squares, and prints its
configures, the property and every tap in window coordinates. Then the output's mode back.

| Run | Xwayland's line | The window | Taps (window coordinates) | Seen (the maintainer) |
| --- | --- | --- | --- | --- |
| 1576x720 | "scaling window ... from 1576x720 to 2780x1264 at 0,0" | 1576x720 at 0,0, `FULLSCREEN` kept | corners 45,41; 1548,50; 1549,691; edges 22,381; 718,51; 1552,299; 743,672 | filled the screen, frame on its edges, sharp |
| 1920x1080 | "... to 2247x1264 at 266,0" | 1920x1080 at 0,0, `FULLSCREEN` kept | corners 40,27; 1894,42; 45,1024; 1890,1032; a tap on the left bar at 0,618 | bars left and right, right |
| 1576x720, turned upright and back twice | "... to 1264x577 at 0,1101 of 1264x2780", then the full screen again | 1576x720 at 0,0 throughout | | bars above and below upright, full screen sideways |

Each time the property was set at the mode change and gone at the end, and the window came back to
2780x1264 ("no longer scaling"). No GPU fault.

**Not tested yet:**
- A Present client (a Vulkan or GL game) while scaled: Present's copy and then the scale, Xwayland's
  ordinary copy path. Desk Job is UTDeck's test.
- Whether Desk Job sets a RandR mode at all. Its borderless "fullscreen" (`coop_fullscreen`) may render
  smaller into a screen-sized window instead, which this does not change.
- XF86VidMode: the same emulation, but no client tried it.

**The cost while scaled:** two GPU passes per frame, the copy of the game's frame into the window (1.1
million pixels at 1576x720) and the scale into the output's buffer (3.5 million). At the full size the
game draws 3.5 million pixels and is flipped with no pass. UTDeck measures whether the trade pays.

In the overlay: Xwayland `e8593637...` and Mir `f83c989f...`, from `tools/xwayland/build.sh` and
`tools/mir1/build.sh` run from clean sources: byte for byte the live-tested builds.

### Items 19 and 20: P17, a picture smaller than its fullscreen window (2026-12-03)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P17), after P15. Aperture Desk Job offered
P15's four screen-shaped sizes, and at 1576x720 held 30 fps at 5.9 to 6.2 W (8 to 10 W at 2780x1264),
but its picture showed 1:1 in the top left corner with black around it, in every display mode of the
game, and a 16:9 size the same.

**Why.** UTDeck read it on the Ace 5: the game's window stays `2780x1264+0+0` and fullscreen, with no
`_XWAYLAND_RANDR_EMU_MONITOR_RECTS`, and Xwayland never logged a scaling line. Desk Job sets no RandR
mode: it keeps a screen-sized window and only makes its Vulkan swapchain (the images it presents)
smaller. Such a picture cannot be flipped (it is not the window's size), so Present copies it into the
window at 0,0, 1:1. A game made for the Steam Deck can do this because gamescope, its compositor,
scales a picture smaller than its window to the screen.

**`xwayland-0006`** (`tools/xwayland/`), Xwayland only, on P15's scaling:
1. **Noticing it.** At each Present that is copied rather than flipped (`xwl_present_execute`, before
   `present_execute_copy`), Xwayland looks at the presented pixmap. A window is *content-scaled* when
   it is a client's top-level window covering its output (at the output's position with its size,
   which a fullscreen window is) and its last two copied Presents were pixmaps smaller than the window,
   at offset 0,0. Once scaling, a Present of another smaller size is taken at once. Any other Present
   ends it: one of the window's size, another offset, a window that no longer covers its output (also
   checked when the window moves or is resized and when the output changes). A Present of part of the
   picture (an update region smaller than the pixmap) neither starts nor ends it.
2. **Scaling.** P15's path: buffers of the window's size (here the output's), filled once with opaque
   black, RENDER's Composite with a bilinear filter and padded edges, reused after Lomiri releases them,
   the whole buffer damaged, opaque for depth 24. The source rectangle is the presented size at 0,0 of
   the window's pixmap (P15's is the whole window); the rest of the window's pixmap is not shown. Fitted
   and centred with bars, filling the screen within 1 % of its shape, as P15. The code that fits and
   sets the scaling is now shared by both. Logged as "XWAYLAND: scaling window 0x... presented WxH to
   ..." (P15's says "from WxH").
3. **Input unchanged.** The window really is the output's size, so pointer and touch stay in its
   coordinates; the game maps them to its picture itself, as under gamescope.
4. **Leaving it.** New buffers and the whole window damaged, as P15. `xwl_present_check_flip()` still
   refuses every scaled window, so the first Present of the window's size is copied, ends the scaling,
   and the next one flips.
5. **P15 first:** a window in an emulated mode is scaled by its mode, and the content rule is not
   looked at for it.

**Live test** (`tools/phone-debug/xwayland-present-scale-test.sh`, new: only Xwayland bind-mounted over
image `c64c9b22...`'s from a tmpfs, Lomiri restarted once, the maintainer's OK; held sideways). The
client, `tools/phone-debug/x11-present-scale-test.py` (new), does what Desk Job's swapchain does: a
borderless screen-sized window made fullscreen, its frames allocated from `/dev/dma_heap/system` and
given to the server with DRI3 `PixmapFromBuffers` (as Turnip's), three of the window's size and three of
the asked size, each with stripes, a white frame, yellow corner squares and a magenta square moving
across. It presents them at 30 a second: 2 s at the window's size, then the asked size, then 3 s at the
window's size again, and counts Present's completion reports ("flip"; Xwayland reports a copy as
"skip").

| Run | Completed | Xwayland's line | Taps (window coordinates) | Seen (the maintainer) |
| --- | --- | --- | --- | --- |
| 2780x1264, 1576x720 for 30 s, 2780x1264 | 60 flip; 895 skip; 89 flip and 1 skip | "scaling window 0x400000 presented 1576x720 to 2780x1264 at 0,0 of 2780x1264", then "no longer scaling" | (none tapped) | filled the screen, right |
| 2780x1264, 1920x1080 for 20 s, 2780x1264 | 60 flip; 596 skip; 89 flip and 1 skip | "... presented 1920x1080 to 2247x1264 at 266,0 of 2780x1264", then "no longer scaling" | the picture's corners 302,39; 339,1197; 2461,1228; 2537,36; the bars 159,659 and 2607,654 | centred with bars left and right, right |

The taps arrive in the screen-sized window's coordinates (the picture spans 266 to 2513 across), as
asked. P15 checked again on the same Xwayland (`x11-mode-test.py`, 1576x720 for 10 s): "scaling window
... from 1576x720", taps mapped into the 1576x720 window (45,34; 62,697; 1543,694; 1551,48), the window
back at 2780x1264 after it. No GPU fault in any run.

**Not tested yet:** Desk Job itself (UTDeck's run: its journal line, the picture, the numbers against
2780x1264). A Vulkan client's swapchain smaller than its window may also get `VK_SUBOPTIMAL_KHR` from
Mesa's X11 code; that is the game's to handle (Desk Job already presents so).

**The cost while scaled** is P15's: Present's copy of the picture into the window (1.1 million pixels at
1576x720) and the scale (3.5 million), against a flip at 2780x1264.

**Desk Job, read on the phone the same evening** (read only, the game running at 1576x720 on the test
Xwayland, borderless fullscreen: `game/steampal/cfg/video.txt` has `coop_fullscreen` 1, `fullscreen` 0;
"steampal" is Valve's name for the Steam Deck). Still drawn 1:1 in the top left corner, and no scaling
line. A read-only watcher (Present's completion and idle reports on the game's window, each idle pixmap's
size read with `GetGeometry`) showed why: the game presents **six swapchain images of 2780x1264**, the
window's size, and every one is flipped (90 of 90 in 3 s). The swapchain is not smaller; the game draws its
1576x720 picture into the top left of window-sized images. So P17's rule, which looks for pixmaps smaller
than the window, never sees one. The cause is in Vulkan's X11 surface, in UTDeck's Mesa 26.3
(`wsi_common_x11.c`, `x11_surface_get_capabilities`): it reports `currentExtent`, `minImageExtent` and
`maxImageExtent` all equal to the window's size, so the only swapchain a game may make is the window's
size, and Mesa makes its images at the size asked (`chain->extent = pCreateInfo->imageExtent`). Desk Job
apparently clamps its own size to that range and keeps drawing at its own resolution (P14's write faults
were the same habit: 2780x1264 drawn into 1192-row images). Mesa's Wayland surface instead reports an
undefined `currentExtent` and `minImageExtent` 1x1, so the program picks the size, and gamescope on the
Steam Deck lets a game's swapchain be smaller than its window too, then scales it. The game's SDL (2.x, in
`game/bin/linuxsteamrt64`) has no Xwayland case and changes no mode in borderless fullscreen, so P15 does
not apply either. What would reach it: UTDeck's Mesa, on Xwayland, reporting the extents as its Wayland
surface does (`minImageExtent` 1x1, at most the window's size), so the game can make a 1576x720 swapchain,
which P17 then scales. Not tried yet.

In the overlay: Xwayland `91156847...`, from `tools/xwayland/build.sh` run from clean sources with
`xwayland-0001` to `0006`: the live-tested build.

### Items 19 and 20: P16, UTDeck's touch controls for X11 games (2026-12-06)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P16). UTDeck's touch controls are an
on-screen gamepad over a game: UTDeck's input helper (`utdeck-input.py`) works a virtual pad from the
fingers on the controls, and UTDeck's MangoHud draws them. A finger on a control must not also be a
touch or a click for the game, so which finger is on which control has to be decided before the client
sees the touch. For Windows games UTDeck's Wine does it (its patch 0035); for X11 games it falls to
the port's Xwayland.

**`xwayland-0007`**, in `hw/xwayland/xwayland-input.c` only, with the same files, rules and messages as
Wine's patch, so one helper serves both:
- Xwayland runs for the whole session, so it finds the helper by fixed names in
  `$XDG_RUNTIME_DIR/utdeck-input/` (UTDeck's helper already writes `touch.layout` there for this):
  `touch` (the helper's datagram socket), `touch.on` (the controls are on), `touch.layout` (read again
  when it changes) and `menu.hold` (UTDeck's in-game menu holds the input). Without the socket nothing
  changes. If the helper does not take a down (a socket left behind), the finger stays the client's.
- At a finger's down on an X11 window: while the menu holds the input, it goes to the helper as `*`;
  with the controls on, a finger on a control goes under the control's name; with them off, it stays
  the client's and the helper is told to show the menu button for 3 s (`s`), and a finger on the
  layout's `menu` within those 3 s goes to the helper as `menu`.
- A finger that goes to the helper gets no `XI_TouchBegin` (so no emulated pointer); its moves and up go
  to the helper too. Messages, one datagram each, no answer awaited: `d ID NAME X Y W H`, `m ID X Y`,
  `u ID`, `c` (Lomiri cancelled the touches), `s`.
- Layout names up to 31 characters (UTDeck's key buttons are `key:NAME`), a name given twice taken from
  its first line as the helper does, and "@" lines (drawing settings) skipped.
- Logged: "XWAYLAND: UTDeck touch controls: N from ..." when the layout is read.

**Where the controls are: the whole screen (the maintainer's choice, 2026-12-06).** P16 asked for the
lookup in the game's picture for a window Xwayland scales (P15 and P17), with a finger on a bar on no
control, because UTDeck's MangoHud draws the controls into the game's own picture. Built that way first
and live-tested (round 5 below). Seeing a 16:9 picture's controls pulled 19 % toward the middle, the
maintainer chose controls over the whole screen whatever the game's resolution: fingers are now looked
up on the window's surface, which for a scaled window is the output's size, bars included, as in
UTDeck's Wine today. For a screen-shaped picture (P15's four sizes, Desk Job's 1576x720 through P17)
nothing differs. For a picture with bars, **UTDeck's drawing no longer matches**: MangoHud cannot draw on
the bars, so the drawn buttons sit inside the picture while their areas are spread over the screen,
until UTDeck draws the controls outside the game's picture. UTDeck's own notes (stage 8, 2026-12-03)
had planned the opposite fix for Wine (looking fingers up in the picture); that is now for UTDeck to
decide again.

**Checks before the phone** (a copy of the new code compiled on the PC with stand-ins for Xwayland's
types): every flow against a real socket (no socket, a socket with no listener, on, off, hold, a cancel,
P15 and P17 windows), and the hit rule against the rule as the layout file writes it: 200,000 random
points on two screen shapes, no difference, all 14 controls hit. The build: no compiler warning in the
file.

**Live on the Ace 5** (the maintainer's OK; Xwayland bind-mounted from a tmpfs over image's
`91156847...`, `tools/phone-debug/xwayland-touch-controls-test.sh`, a Lomiri restart for each build).
`tools/phone-debug/utdeck-touch-recorder.py` stood in for UTDeck's helper (UTDeck's default layout, the
marker for the round, every datagram printed); the X11 test clients printed the presses the window got,
and drew the controls' areas (their new `controls` option). Phone sideways unless said:

| Round | Build | Result |
| --- | --- | --- |
| Controls on, the first try (no boxes drawn) | picture | the left stick to the helper (one down, 402 moves, an up), no press; the middle a press; taps meant for A and the menu landed 0.13 and 0.07 heights off them, presses, as the rule says |
| Controls on, held upright | picture | the layout is landscape: in a 1264x2780 picture each control is about 2.2 times bigger against the width, and the boxes covered most of the screen (the maintainer's screenshot); no taps |
| Controls on | picture | A and the menu to the helper (`a`, `menu`), the left stick twice (83 moves); the middle a press; no press for the others |
| Controls off | picture | A and the middle: presses, each with `s`; the menu 1.9 s later: to the helper, no press; the menu again 5.8 s after the last `s`: a press and a new `s` |
| No helper (its recorder had ended) | picture | four taps, four presses: nothing changes without the socket |
| The menu holds the input | picture | the middle, A and the top: all three to the helper as `*`, no press |
| P15, 16:9 mode (1920x1080, bars) | picture | A to the helper at 0.858, 0.718 of a 1920x1080 picture; the left bar a press at the window's edge; the middle a press; the stick to the helper |
| P15, 16:9 mode | whole screen | A to the helper at 2425, 911 of 2780x1264; three taps at the left bar's inner edge `dpad` (one at x 252, on the bar); a tap further left, on no control, a press; the middle a press; the stick to the helper |

No GPU fault, no Lomiri abort. Not run: a P17 window. Its test window came up at 2780x1192 under
Lomiri's bar instead of fullscreen, twice (19:10 and 19:13), so Xwayland did not scale it; 0007 changes
only touch input, so that is not this change. Under the whole-screen rule a P17 window is looked up on
its output-sized surface like the fullscreen window of the rounds above, which the PC checks cover.
**Found, for later:** why `x11-present-scale-test.py`'s window stays under the bar now (it went
fullscreen on 2026-12-03); the screen probe's and the mode test's windows went fullscreen the same
evening. Also learnt: with Lomiri on its home screen the X screen stays portrait even with the phone
sideways, so a test that needs a landscape mode first needs a window in front (a plain fullscreen one).

The phone keeps the test Xwayland (`66163a00...`) bind-mounted until its next reboot; with no helper
running it behaves as the image's.

In the overlay: Xwayland `66163a00...`, from `tools/xwayland/build.sh` run from clean sources with
`xwayland-0001` to `0007`: the live-tested build.

Image with it (2026-12-06): `ubuntu.img` `17b04117...`, `userdata-ut.img` `8186b8e7...` (log
`out/build-rootfs-p16.log`); read back from the image: `usr/bin/Xwayland` `66163a00...` (0755), and as in
the image before, `usr/bin/adbd` `6ecb71f9...`, `usb-recheck.py` `91d7bea8...` and the packaged
`usr/sbin/usb_moded` `9f526143...`. Sent over USB networking (`10.15.19.82`), checksum checked on the
phone. To check after its reboot: Xwayland from the image with no mount; an X11 window's taps unchanged
with no helper running.

**The boot check** (image `17b04117...`, 2026-12-06, boot at 19:29): `Xwayland` (`66163a00...`), `adbd`,
`usb-recheck.py` and `usb_moded` read from the image, no test mounts; the test leftovers in `/tmp` and
`/run/giuliac-touch` gone. Xwayland started by Lomiri from the image's file (`:0 -rootless ... -terminate`,
no `-shm`). Failed units: `console-setup` only (always); 46 kinds of error line against 53 the boot
before, none new; no GPU fault. USB in `giuliac_dev`, the gadget bound. With no UTDeck helper running
(no `utdeck-input` directory this boot), taps on A's and the menu's places and the middle of a fullscreen
X11 window all reached the window as presses. **Done** in the image.

**For UTDeck:** nothing to set for the lookup; the helper's files are the ones it keeps already. To
decide: drawing the controls over the whole screen (outside the game's picture) for games with bars,
for Wine and X11 alike, and Wine's patch 0035 left on the whole surface (it is already) rather than
moved into the picture. The X11 test with a game (Desk Job by touch) is UTDeck's stage 7.5, L16.

### Items 19 and 20: P18, a rootful Xwayland that is an app's window (2026-12-07)

Asked from UTDeck (`stage6-port-items-for-giuliac-ut.md`, P18 of 2026-12-06 and its addition of
2026-12-07). UTDeck's stage 8.8 runs Steam's interface on the GPU on a rootful Xwayland of its own
(`Xwayland :N -geometry 2780x1264 -fullscreen`; *rootful* = Xwayland shows its whole X screen as one
Wayland window, unlike Lomiri's rootless `:0`, where each X11 window is a window of its own). Steam lives
there all the time, as it lived on Xvfb, also while UTDeck's app is closed. Asked:
1. the window's app id from an environment variable, so it is UTDeck's window;
2. fullscreen without `wp_viewporter` (Mir 1.8 has none; upstream then ignores `-fullscreen`);
3. a start hidden on request: X clients run, but there is no window on Lomiri;
4. shown and hidden while it runs, by something an X client can set;
5. a close from Lomiri (the card swiped away) hiding the window instead of ending the X server.

**`xwayland-0008`**, Xwayland only; a rootless Xwayland (Lomiri's `:0`) is unchanged:
- **The app id:** `XWAYLAND_APP_ID`, Xwayland's own `org.freedesktop.Xwayland` without it.
- **Fullscreen:** `-fullscreen` is kept without a viewport, and the screen is shown unscaled. Asked was
  "when the screen's size equals the output's", but Mir tells only Lomiri's own Xwayland that the output
  is turned (`mir1-0003`), so this Xwayland sees the portrait 1264x2780 output and such a check would
  refuse a landscape screen. Lomiri sizes the window itself (`qtmir-0004` turns a fullscreen window's
  area while Lomiri is landscape). Logged at the start: "no viewport support in the compositor:
  fullscreen without scaling, the screen stays 2780x1264"; a size from Lomiri other than the screen's is
  logged once each ("the compositor gives the fullscreen window ...").
- **Shown and hidden:** only with `XWAYLAND_HIDDEN` set (1: starts hidden, 0: starts shown); without it,
  upstream's behaviour (no property, a close ends the server). The root window's `_XWAYLAND_SHOWN`
  (CARDINAL, 1 shown, 0 hidden) is set by Xwayland at its start and at each change it makes; an X client
  that writes it shows or hides the window; deleting it changes nothing.
  - Hidden: the `xdg_toplevel` and `xdg_surface` destroyed and no buffer on the surface. Read in Mir 1.8.3
    first (`window_wl_surface_role.cpp`, `wl_surface.cpp`): the toplevel is the surface's role, its end
    removes Lomiri's window, and the same `wl_surface` takes a new one later. Xwayland keeps the surface
    and its buffers, drops a frame callback Lomiri may never answer now, and keeps the damage.
  - Shown: a new toplevel as at a start (title, app id, fullscreen at its first configure), the whole
    screen drawn into its first buffer.
  - A close from Lomiri (`xdg_toplevel.close`) hides the window and sets `_XWAYLAND_SHOWN` to 0.
  - The state outlives a server reset. Xwayland resets when its last client leaves (unless `-noreset`),
    which makes the root window and its surface again, so the state lives outside the screen.
  - Not with `-decorate` (logged, ignored).
  - Logged: "XWAYLAND: the rootful window starts hidden", "... shown (_XWAYLAND_SHOWN)", "... hidden
    (closed by the compositor)".

**Found on the way: a rootful Xwayland has no Present of its own.** Upstream enables Xwayland's Present
only when rootless (`xwl_screen_init()`: `if (xwl_screen->glamor && xwl_screen->rootless)`). A rootful
screen gets the X server's generic one: every frame copied into the screen, on a 60 Hz clock of its own
that never looks at the Wayland surface. The first build also had Present stop flipping onto the hidden
window and slow its timer to once a second. The test showed frames completing 30 times a second while
hidden and the MSC (Present's frame counter) going up 60 a second, shown or hidden, and a build with a
debug line showed Xwayland's Present timer never ran; so those parts were taken out. Slowing the generic
clock while hidden would make the MSC jump, which clients do not expect, so it is left alone. What that
means for UTDeck:
- no client ever waits on the hidden window;
- a client that keeps drawing while hidden keeps drawing at up to 60 frames a second (into the X screen,
  not into Wayland buffers), so minimizing Steam's windows inside the screen when it is hidden, as UTDeck
  plans, is what stops Steam's drawing;
- nothing is flipped on a rootful screen: every frame is copied once (P7's flips are for `:0`).

**Live on the Ace 5** (the maintainer's OK; UTDeck in front, held sideways). A second, test Xwayland
from `/tmp` as `:51 -geometry 2780x1264 -fullscreen`, with UTDeck's app id `utdeck.alphaliu01_utdeck`,
beside Lomiri's `:0` and UTDeck's Steam on Xvfb `:50`, neither touched; Lomiri not restarted
(`tools/phone-debug/xwayland-rootful-test.sh`). `tools/phone-debug/x11-rootful-show-test.py` made a
window of the screen's size, presented DRI3 frames as a FIFO swapchain does (30 a second at most), and
set or watched `_XWAYLAND_SHOWN`:

| Step | Result |
| --- | --- |
| Start with `XWAYLAND_HIDDEN=1` | "the rootful window starts hidden", `_XWAYLAND_SHOWN` 0, nothing on Lomiri |
| Shown, hidden, shown by the property (three runs) | fullscreen with no top bar, in UTDeck's card, gone and back at each change (the maintainer); frames completed at 29.7 a second throughout, all copies; the test Xwayland's CPU 0.14 s per 10 s hidden, 0.25 s shown |
| A reset with the window shown | it came back shown: Lomiri first gave 2780x1192 (logged), then kept the fullscreen ("Initial window state is fullscreen, not using saved state") |
| A reset with the window hidden | it came back hidden ("starts hidden") |
| The card swiped away during a watch | the window gone; `_XWAYLAND_SHOWN` 0 from Xwayland 1.4 s into the watch ("hidden (closed by the compositor)"); the X server (the same process) and the client went on, frames at 29.8 a second; UTDeck's own window stayed (the maintainer) |

No GPU fault; no crash line in the test server's log. Lomiri's "Received a surface count changed event
from an app that's not in the Launcher model" came with each show, as it does for UTDeck's own windows
all through this boot (from 15:34, before the test). Not run on its own: a start with
`XWAYLAND_HIDDEN=0`, which takes the same path as the reset with the window shown. Afterwards the test
Xwayland was stopped and its file removed from `/tmp`.

In the overlay: Xwayland `590527b3...`, from `tools/xwayland/build.sh` run from clean sources with
`xwayland-0001` to `0008`: the live-tested build.

Image with it (2026-12-07): `ubuntu.img` `d79fc655...`, `userdata-ut.img` `485e5a93...` (log
`out/build-rootfs-p18.log`); read back from the image: `usr/bin/Xwayland` `590527b3...` (0755), and as in
image `b3ca51e8...`, `performance-service.py` `65a778ec...` and Mir's `libmir1server.so.53` `a78ef364...`.
Sent over Wi-Fi (`10.0.0.113`), checksum checked on the phone.

**The boot check** (image `d79fc655...`, 2026-12-07, boot at 16:34, kernel `6.1.175-halium-g101ab54c2109`):
`Xwayland` (`590527b3...`), `performance-service.py` (`65a778ec...`) and Mir (`a78ef364...`) read from the
image, no mounts over them; `ubuntu.img.new` and the test's `/tmp/giuliac-rootful` gone. Lomiri started
its `:0` Xwayland from the image's file at a test client's connection (`:0 -rootless ... -terminate`, no
`-shm`, on the GPU), with no `_XWAYLAND_SHOWN` (rootless, unchanged). 518 modules loaded, ntsync,
`hci_vhci`, `usb_f_mtp` and `bluetooth` among them; `Performance1` version 3. Failed units:
`console-setup` only (always); 46 kinds of error line against 47, 49 and 51 the three boots before, none
new; no GPU fault. Wi-Fi and mobile data connected; USB in `giuliac_dev`, the gadget configured.
**Done** in the image.

**For UTDeck:** start `Xwayland :50 -geometry 2780x1264 -fullscreen` with `XWAYLAND_HIDDEN=1` and
`XWAYLAND_APP_ID=utdeck.alphaliu01_utdeck`; set `_XWAYLAND_SHOWN` on the root window (CARDINAL, format
32, one item) to 1 to show and 0 to hide, and watch the root window's PropertyNotify for Xwayland's own 0
after a close. A reset (Steam's last X connection gone) keeps the state. Not checked in the port: Steam
on it, Lomiri's landscape rule from UTDeck's desktop file for this window, and whether Lomiri pauses it
with UTDeck's app.

## Part F: new ideas

### 21. NTSync

#### What it would give

- Upstream Wine uses `/dev/ntsync` by itself since Wine 10.16 (2025-10): both UTDeck bases
  (Hangover's Wine 11.16 and Proton's Wine 11.0) are newer, so neither needs patches, only a kernel
  that has the driver. That is its advantage over fsync, which only Proton's Wine carries.
- How much it gains is bounded by UTDeck's own measurement on stone (UTDeck `stage3.3-wine-base.md`,
  step 1, with server-side synchronization):
  - one wineserver round trip costs about 17 µs (native ARM64) to 25 µs (through FEX);
  - Ys IX: about 200 requests per frame, about 7 % of a frame spread over all threads, but the game
    is GPU-bound, so close to nothing to gain;
  - ATRI (CPU-bound): about 1.7 % of a frame, and its main thread is blocked only 8 % in all.
  - The large NTSync numbers published for desktop games compare it with plain server-side
    synchronization in games with heavy synchronization traffic. UTDeck's measured games are not
    those, so "a lot faster" is not expected for them; it can matter for a game with much more
    server traffic (UTDeck's `wineserver-cost.sh` shows that in a minute).
- What it also removes: wineserver's own CPU time (8 to 18 % of a core on stone), and part of the
  waiting on a slow round trip in CPU-bound games.

#### How it would be done on this port

- As an **external module**, the same way `hci_vhci.ko` is built (`tools/build-rootfs.sh`, against
  `out/kernel`): the kernel tree and its KMI stay untouched, so the stock modules keep loading and
  the release string stays clean.
- The source: `drivers/misc/ntsync.c` and `include/uapi/linux/ntsync.h` from a recent stable kernel
  (6.14 or later, with its fixes). It uses kernel helpers newer than 6.1 (the scoped locking of
  `cleanup.h`, from 6.5, among others), so the backport rewrites those parts by hand. Community
  DKMS packages exist, but their users report build failures on kernels older than about 6.12; none
  is known to build on 6.1.
- A udev rule gives `/dev/ntsync` to phablet.
- In UTDeck's repository: Wine built with the `linux/ntsync.h` header available (UTDeck builds in an
  Ubuntu 24.04 container, whose kernel headers predate it), and each base's way of choosing NTSync
  over fsync checked.

#### Suggestion

Worth trying, because it is small and contained: one module, one udev rule, no Wine patches. But
it should be **measured, not assumed**: UTDeck's `syncbench` (one round trip) and
`wineserver-cost.sh` on two or three games, without and with the module, once item 14's games run.
Keep it only if a game gains. Risk: a bug in a backported driver is a kernel crash, so the
backport follows upstream's stable fixes, and the module is loaded only for testing until it has
run games for a while.

#### Built and loaded by hand (2026-11-29, UTDeck's port item P5)

Why now: UTDeck's stage 6.4 (in its repository) measured fsync on Proton's base with Need for Speed
Most Wanted (32-bit, the most wineserver load of its stage 6.1 games): wineserver went from 21 to 26 %
of a core to 1 %, and the game from 38 to 39 fps to 60 on a cool phone. NTSync does the same work in
the kernel, with Windows' own rules, and both UTDeck bases can use it, so the maintainer chose to try it
next and compare it with fsync.

The source, in [kernel/ntsync](../kernel/ntsync): upstream Linux v6.18's `drivers/misc/ntsync.c` and
`include/uapi/linux/ntsync.h`, unchanged (byte for byte the same as v6.17's), with upstream fix
`61611481f7b5` ("ntsync: reject wait ioctls with zero owner", 3 lines: a wait without an owner gets
`EINVAL`, as the driver's documentation asks) as a patch. What the plan above expected turned out
unneeded:
- no hand rewrite: the driver has no scoped locking (`guard()`) or other helper newer than 6.1, and
  it built against this kernel without a warning;
- the timer change of the existing GKI backport (The412Banner's, for a Snapdragon G3 Gen 3 handheld's
  `6.1.75-android14-11`): this Halium kernel exports `schedule_hrtimeout_range_clock()`
  (`out/kernel/Module.symvers`), which stock GKI trims away;
- no udev rule: the driver sets the node's mode to 0666 itself (upstream `fa2e55811ae2`).
Left out: upstream fix `180a232ea780` (time namespaces), which calls `do_timens_ktime_to_host()`, not
exported by this kernel; nothing on the phone runs Wine in a time namespace. The later upstream changes
(`kzalloc_obj`, `FD_PREPARE`) are new kernel APIs only, no behaviour.

The build, [tools/build-ntsync.sh](../tools/build-ntsync.sh): an external module against
`out/kernel`, the same way as `hci_vhci.ko`, with `clang-r563880c`; it stops on any compiler warning
or a `vermagic` other than `out/kernel`'s release (`6.1.175-halium-g401c752bf56d`). Debug info is
stripped, then the module is signed with that build's key (`out/kernel/certs/signing_key.pem`,
`scripts/sign-file`, SHA-256). The key is the one the running kernel trusts: its identifier
`d656ec89...35324ae6` is in `/proc/keys` as "Build time autogenerated kernel key". (The kernel
checks signatures but does not require them, `CONFIG_MODULE_SIG=y` without `MODULE_SIG_FORCE`;
unsigned, a module still loads but marks the kernel `E`.) `tools/build-rootfs.sh` puts it in the image
at `/usr/lib/modules/giuliac/ntsync.ko`, not loaded. Two builds are the same code but not the same
file: the module records the build directory's path (in its warning table, so both builds use
`out/ntsync-build`) and this repository's git version (`scmversion`, such as `g5b4005f3e2ac`, with
`-dirty` while files are uncommitted), and the signature changes with them. The module in image
`fa55280d...` has the same `.text`, `.rodata`, `.data` and warning table as the one tested below.

The first load (the maintainer's OK at that moment; the module from `/run`, so gone at reboot), on
image `36966149...` (up 14 h): `insmod` returned 0, and `/dev/ntsync` appeared as `crw-rw-rw-
root root 10, 100`, the module as `ntsync` (`/sys/module/ntsync`, which UTDeck's logs read). The module's
taint is `O` only (out of tree, as `hci_vhci.ko`), so the signature was accepted; the kernel's taint
value stayed 12804 (it was `O` and `E` already from the unsigned `hci_vhci.ko`, and `W` from an earlier
warning). `dmesg` had nothing from the driver.

The test, [ntsync_test.py](../tools/phone-debug/ntsync/ntsync_test.py), as phablet: The412Banner's
smoke test, changed for the owner fix (its waits passed owner 0, which the fixed driver rejects) and with
two checks added. 14 of 14 passed, in each of 4 runs:

| Check | Result |
| --- | --- |
| the node a character device, mode 0666; opened read and write | yes |
| a semaphore wait timing out on the monotonic clock (100 ms) | `ETIMEDOUT` after 101.5 ms |
| the same on the realtime clock (80 ms) | after 81.6 ms |
| a zero timeout | `ETIMEDOUT` at once |
| woken by a release from another thread (after 50 ms) | after 51.7 ms, index 0 |
| wait-all on a semaphore and an unset event, then set | blocks, then succeeds |
| a mutex taken twice by one owner, then asked by another | count 2; the other times out |
| a wait interrupted by a signal | `EINTR` after 51.0 ms |
| a wait with owner 0 (the upstream fix) | `EINVAL` |

Loading at every boot, written but **shipped disabled** (the module stays loaded by hand,
`sudo insmod /usr/lib/modules/giuliac/ntsync.ko`, until it has run games for a while):
[giuliac-ntsync.service](../overlay/system/usr/lib/systemd/system/giuliac-ntsync.service) runs
[ntsync-load](../overlay/system/usr/libexec/giuliac/ntsync-load) after the A/B slot's boot is marked
successful and the session is up, never in early boot. It waits 15 s, writes a marker
(`/var/lib/misc/giuliac-ntsync-loading`, persistent), loads the module, and removes the marker after
60 s stable. A marker still there at the next boot means the load crashed the phone (or it was
restarted within that minute): that boot skips the module and switches it off
(`/var/lib/misc/giuliac-ntsync-off`, removed by hand to try again). Why the guard: The412Banner's
backport first loaded its module at boot and left its device in a boot loop that ended in a factory
reset. Enabling it later is a link in `graphical.target.wants`.

Image `fa55280d...` (2026-11-29): the boot log as before (no new errors), `giuliac-ntsync.service`
disabled and inactive, no `/dev/ntsync` and no guard files. Then, with the maintainer's OK, the image's
module loaded by hand: `/dev/ntsync` `crw-rw-rw-`, the module's taint `O` only, nothing in `dmesg`, and
the test 14 of 14 as phablet, in each of 4 runs.

Loaded at every boot (2026-11-29, the maintainer, after game tests with NTSync in UTDeck):
`giuliac-ntsync.service` enabled, by a link in `graphical.target.wants` as `giuliac-boot-successful`
has. It is `Type=exec`, so `graphical.target` does not wait for the loader's 15 s delay and 60 s
guard. The guard counts any restart in the first 75 s after a boot as a crash, so a restart that early
switches the module off as well; `sudo rm /var/lib/misc/giuliac-ntsync-off` turns it back on from the
next boot. The loader's messages are in `journalctl -u giuliac-ntsync`.

Image `e664a2cd...` (2026-11-29): the unit started at 9.0 s after boot, loaded the module at 24.1 s
(`/dev/ntsync` `crw-rw-rw-`, the module's taint `O` only), and printed "stable for 60 s" at 84.1 s, the
marker gone and no switch-off file. `graphical.target` came at 14.7 s, as before. The test 14 of 14 as
phablet, in each of 4 runs. The boot log as before but for 5 lines from PulseAudio ("Found duplicated
D-Bus path" for the Bluetooth adapter and its 4 paired devices) at 17.3 s, 60 ms after bluetoothd
started: PulseAudio got them both from bluetoothd's reply and from its announcements and kept one of
each; a race of the start order, not seen in the 6 boots before, its Bluetooth module loaded once.
(`systemctl is-enabled` says `disabled` for this unit, as for `giuliac-boot-successful`: it counts only
links in `/etc`, not the image's own in `/usr/lib`.)

What UTDeck needs from the port is only `/dev/ntsync`, open to phablet, and the module named `ntsync`;
no D-Bus interface. UTDeck's own tests come next (its stage 6.4: `syncbench` and `wineserver-cost.sh`
on NFSMW against fsync). Risk: a bug in the driver is a kernel crash (the phone reboots), not damage;
it touches no hardware value.

### 22. An NPU upscaler (as vela)

#### What vela is

[vela](https://github.com/zrprod9-cmyk/vela) (read 2026-11-27) is a Decky plugin for armadaOS on
Snapdragon handhelds:
- it replaces a game's upscaler (DLSS, FSR 2/3, XeSS) through its own OptiScaler fork (an ARM64EC
  build) with FSR 4, and runs FSR 4's neural network on the Hexagon NPU through a Vulkan layer and
  a daemon (QNN 2.47, HTP);
- if the NPU is late for a frame, that frame runs on the GPU, so the game never waits;
- it works in a handful of games (Resident Evil 4, Control, Bright Memory: Infinite, Into the Dead:
  Our Darkest Days, Deep Rock Galactic), not in games without DLSS, FSR or XeSS, nor with
  anti-cheat;
- reported numbers: Control 8.32 ms on the NPU (Retroid Pocket 6, SM8550); Deep Rock Galactic at
  1920x1080 about 6.5 % faster;
- SM8650 is listed, but checked only by a contributor (a Lenovo Legion Tab Gen 3), not by its
  authors, who test on SM8550;
- licences: its code is GPL-3.0; it ships Qualcomm's QNN runtime in its own image under the
  Qualcomm AI Stack License, which allows distribution only inside an application.

#### What differs here

- armadaOS runs a mainline kernel with the upstream FastRPC driver (`/dev/fastrpc-cdsp`) and a
  glibc `libcdsprpc`. This port runs the vendor's kernel and FastRPC driver (`/dev/adsprpc-smd`)
  with the vendor's Android `libcdsprpc.so`. So vela's NPU package does not run here as it is.
- Two ways that look possible, both untested:
  - QNN's Android build with the vendor's `libcdsprpc.so`, loaded through libhybris into the game's
    process, as the vendor's EGL is;
  - a helper process inside the Android container that runs the network, with frames shared as
    dma-buf buffers.
- In favour: the cDSP is up (`cdsprpcd`), and the vendor ships the unsigned protection domain
  (`fastrpc_shell_unsigned_3`), which lets code that Qualcomm did not sign run on the DSP.

#### Where each part lives

- **In this repository**: a tested NPU path: device access for the game's user, the cDSP and its
  unsigned domain working from the Ubuntu side, and one small QNN HTP test network running through
  it (a "hello world"), with its time per run. The NPU's heat is handled by the vendor's
  thermal-engine (the NSP zones, item 7).
- **In UTDeck's repository**: everything on the game side: OptiScaler, FSR 4, the Vulkan layer, the
  models, per-game settings. That part is the same on every Snapdragon phone UTDeck supports.

#### Suggestion

After item 14, in this order:
1. FSR 4 or another upscaler on the **GPU** first, through OptiScaler. vela itself falls back to the
   GPU, so this part is needed anyway, and it shows whether the upscaler's GPU time is a real share
   of the frame on the Adreno 750.
2. Only if it is: the NPU "hello world" (above), to learn whether QNN runs through libhybris at all,
   and what one run costs.
3. Then the network moves to the NPU.

To check before step 2: the licence terms for FSR 4's network and for QNN's runtime (a user
download may be needed instead of shipping it), and whether the vendor's DSP libraries accept QNN's
Android build.

## Order of work (proposed)

1. Item 1 (tools), then item 9 and 10 early: Turnip on the a7xx is the largest unknown for the whole
   stage, and reading it costs little.
2. Items 2, 3 and 4 (the display), 6, 7 and 8 (performance).
3. Items 11, 12 and 13 (UTDeck installed), then 14 (the first numbers) and 15 (dolphin-ut).
4. Items 17 and 18 (the display for games), 19 and 20 (X11).
5. Items 21 and 22 once games run (both need item 14's numbers to judge); item 5 and 16 when they
   fit.

## Decisions for the maintainer

1. The order above, or another.
2. NTSync (item 21): an external module, tried and measured once games run (recommended), or not at
   all.
3. NPU upscaler (item 22): GPU upscaling first, the NPU check after (recommended), or the NPU check
   first.

## Risks

- **Turnip on a7xx with UTDeck's presentation** (item 10) is the stage's largest risk: UTDeck's
  patches were written for a6xx, and a UBWC buffer reaching Lomiri would give wrong pictures.
- A Mir rebuild (items 2, 17, 18) ties the overlay to one Mir build: the build script checks the
  installed package version, as stone's byte patch checks its hash.
- Q-Sync (item 18) depends on how Mir commits frames; it may need more Mir work than level 1.
- OpenGL inside X11 (item 20) may need new Mesa code (GBM over Turnip).
- A backported kernel driver (item 21) can crash the kernel; it is tested before it is loaded at
  every boot.
- NPU work (item 22) depends on Qualcomm's proprietary runtime and its licence.
- Thermal profiles (item 7): only the vendor's own; none is edited.

## Events

- 2026-11-27: stage 3 started (the maintainer); read-only snapshot of the CPU, GPU, thermal,
  memory, device access and NPU nodes; NTSync and the NPU upscaler added.
- 2026-11-27: scope corrected (the maintainer): stage6-new-phone.md's "stage 6" is UTDeck's
  numbering, and all of it is this stage's work (Parts C, D and E); the roadmap's stage 6 merged
  into stage 3.
- 2026-11-27: the order of work as proposed (the maintainer); item 1: stone's tools ported, with
  the battery added, and a baseline runner with vibration cues.
- 2026-11-27: item 1's baseline (the maintainer): the app drawer at 116 to 120 fps, System
  Settings at 40 to 47 with the GPU and the big CPU clusters at their floor; 0.4 W still, 1.5 W
  scrolling.
- 2026-11-27: item 9: UTDeck's stage 0 checks on this port (`utdeck-stage0.py`, `wlegl-probe.py`):
  fsync, `userfaultfd` (user mode), `uinput`, LSE2 and RCPC2, linear `android_wlegl` buffers; the
  three fastest cores parked at idle by `core_ctl`; item 9 done.
- 2026-11-27: item 10, step 1: UTDeck's Turnip creates a device on the Adreno 750 (Vulkan 1.4.354),
  a Wayland surface on Lomiri, DXVK 2.7.1's features 41 of 41, and the 16/8-bit storage DXVK 3 needs.
- 2026-11-27: item 10, step 2: Turnip presents through `android_wlegl` at the panel's 120 Hz, 0.6 ms of
  CPU per frame; colours right, no tearing (the maintainer).
- 2026-11-27: item 10, step 3: zink on Turnip gives OpenGL 4.6 and ES 3.2 (all checks pass); with vsync
  waiting 74 fps (zink's own wait), with UTDeck's defaults (no vsync wait, a limiter) a steady 60, 90
  and 116 to 120; step 4 moved to item 13; item 10 done.
- 2026-11-27: item 3: a live switch through the vendor's `IDisplayConfig` (`setActiveConfig`) works under
  the running Lomiri (60, 90, 120, no flicker); Mir knows only its start mode; apps' animations run at
  twice the real speed (Qt 5's fixed 16.67 ms step, no refresh rate reaching apps).
- 2026-11-27: item 3, design agreed (service, Mir, apps, UI); step 3: the rate is lost in qtubuntu's
  `ubuntumirclient` (no `refreshRate()` override, so 60; change signals never sent).
- 2026-11-27: item 3, step 3: qtubuntu patched and rebuilt (`tools/qtubuntu/`); live, an app's animations
  at their real speed (180 degrees a second, Qt's step 8.33 ms) instead of twice it.
- 2026-11-27: image `9e240d6c...`: the patched qtubuntu from boot; apps' animations at their real speed,
  and their frame counters right (120 a second).
- 2026-11-27: item 3, step 2: Mir's Android platform patched (`tools/mir-android2-platform/`): a live
  switch now reaches the system compositor, Lomiri and apps (new and running); apps render 60 frames
  at 60 Hz, animations at their real speed.
- 2026-11-27: item 3, step 1: a mode switch waits for the composer's next commit; Mir patch 0002 answers
  the composer's redraw request; the service `io.giuliac.Display1` (`giuliac-display.service`) switches
  60, 90 and 120 live within 250 ms on a still screen and keeps the choice.
- 2026-11-27: image `010d75cc...`: the service from boot (rates 60, 90, 120); a saved rate set at start; the
  rate kept through screen off and on (the maintainer); back to 120.
- 2026-11-27: item 3, step 4: the refresh rate slider in System Settings > Brightness (live: snaps to 60,
  90, 120 and switches at once, the maintainer).
- 2026-11-27: image `a3ba62ff...`: the slider from the installed files (the maintainer); item 3 done.
- 2026-11-27: item 18: Q-Sync through the vendor service (mode 3 sets the connector's `qsync_mode`) has no
  visible effect in config 0; in config 3 (`oplus_fhd_120`, OnePlus's osync timing) it changes the frame
  timing, but in pairs (8.5 / 41.5 ms for 47 fps); not understood yet.
- 2026-11-27: item 18: the pairs explained (OnePlus's osync window closed: `qsync_min_fps` 0); the minimum is
  given through the Q-Sync value itself (`0x5C` marker, `setQsyncMode(0, 0x5C00001E)`): frames then go out
  at once and the panel refreshes only per frame, but the TE stays on the 8.33 ms grid.
- 2026-11-27: item 18: 94 and 72 fps in the frame-driven mode: the TE stays on the 120 Hz grid; no rate off
  it. Even caps come from whole multiples of the panel's rates (30, 36, 40, 45, 60 between 30 and 60).
- 2026-11-27: item 17 measured: a running client follows a live switch; the panel runs 0.15 % fast
  (90.131 Hz), so caps must be the measured rate / n; with the rate exact, the limiter's phase decides,
  as Lomiri commits about 19.5 ms after the swap; the lowest panel rate the cap divides is the better one.
- 2026-11-27: item 17: the display timing interface (`io.github.alphaliu01.utdeck.DisplayTiming1`, the
  maintainer's choice of namespace) in item 3's service: measured modes, cap requests held by a process,
  the timing file for a limiter, a VRR test mode; live, 30 and 60 fps even, 45 within 2 %, 40 within 3.5 %.
- 2026-11-27: item 17: MangoHud's limiter random-walks (34 % of frames off at the exact cap); UTDeck's
  MangoHud patch 0004 and `game-run.sh`; the best phase differs per client (5.5 ms between gltest and
  vkcube), so the service searches it per game; after the search 30, 40, 45 and 60 fps within 0 to 2 %.
- 2026-11-28: item 12: UTDeck's boost refused by this kernel (uclamp needs `CAP_SYS_NICE`); with it set as
  root Stray ran 25 to 30 % faster; the Boost1 service and UTDeck's `utdeck-boost.py` use it (app 0.3.59).
- 2026-11-28: item 23: no throttling on the surface temperature (the vendor's thermal-engine has no rules,
  OnePlus's horae missing from Halium's system image and only an estimator); horae from crDroid's
  `system_ext`, and thermal-engine rules on `skin-msm-therm` at 55 and 62 °C (the maintainer's values).
- 2026-11-28: item 17: UTDeck's runtime `11.16-20261128` published (the maintainer's request; MangoHud patch 0004
  and Wine patches 0021-0027), installed on the phone with `get-runtime.sh` (checked against `runtimes.list`).
- 2026-11-28: item 23: the throttling nerfed the X4 (each rule stepped its device alike); now the GPU and the
  A720s and A520s give way at 55 °C, the X4 only at 62 °C and not below 2.5 GHz, sampled every 5 s.
- 2026-11-28: item 3: a black screen after a wake (the compositor restart of Mir patch 0002 racing the panel's
  power-on); 0002 no longer answers redraw requests within 1.5 s of a power change; 30 of 30 wakes fine.
- 2026-11-28: item 4: the top panel 128 px (Android's 140 px looked too tall) with cutouts for the camera and
  the corners, from OnePlus's framework overlay.
- 2026-11-28: item 12 (UTDeck's P8): game controllers' raw HID nodes (`hid-sony`, `hid-playstation`,
  `hid-nintendo`, `hid-steam`) opened to the seat's user with a udev rule; live, Wine takes the
  DualShock 4 clone through hidraw, but then not in XInput, so UTDeck's SDL path and patch 0028 stay.
- 2026-11-29: item 12 (UTDeck's P11): a CPU floor in a user's own cgroups was capped at 0 by three root
  groups above them; a `user@.service` drop-in sets their `cpu.uclamp.min` to `max` as each user's
  manager starts; live, a 50 % floor in a test scope applied (512) once `app.slice` was lifted too.
- 2026-11-29: image `36966149...`: item 12's floor drop-in from boot, the three groups at `max`, those below
  at 0; a test scope's 50 % floor applied (512) with `app.slice` lifted by phablet.
- 2026-11-29: item 21 (UTDeck's P5): NTSync's driver, upstream v6.18 with fix `61611481f7b5`, built as a
  signed external module; loaded by hand, `/dev/ntsync` 0666 without a udev rule, the smoke test 14 of 14
  as phablet; in the image unloaded, with a guarded boot loader shipped disabled.
- 2026-11-29: image `fa55280d...`: boot clean, the NTSync loader disabled as shipped; the image's module loaded
  by hand, `/dev/ntsync` 0666, the test 14 of 14.
- 2026-11-29: item 21: the NTSync module loaded at every boot (the maintainer, after game tests), by
  `giuliac-ntsync.service` with its crash guard.
- 2026-11-29: image `e664a2cd...`: NTSync loaded at boot (24 s), 60 s stable, the test 14 of 14 as phablet.
- 2026-11-30: item 12 (UTDeck's P1): `io.github.alphaliu01.utdeck.Performance1`: while a game holds it, the
  vendor's clock caps lifted through its perf HAL (only the cap resources of its Performance mode, the
  maintainer's choice) and one of five thermal balance levels (the same 55/62 °C stages, a different
  order per level); live: caps lifted and put back, the five levels switched in 0.2 s, the GPU floor in Hz.
- 2026-11-30: image `41880290...`: boot clean; `Performance1` started by D-Bus on a first hold, the caps and
  level 2 for its process, put back when it ended.
- 2026-11-30: item 6 (UTDeck's port item P3): `mod_percent` is honoured, and at 100 a GPU-bound load
  already reaches 903 MHz. In Stray, 100 against 200 made no difference: the GPU sat at the maximum that
  stage 1 allowed, which fell from 903 to 231 MHz in a minute after 55 °C (75 fps down to 14). No change.
  The A/B on a cool phone was skipped (the maintainer: 903 MHz lasts only seconds under the current rules).
- 2026-11-30: item 12 (UTDeck's P1 follow-ups): the perf HAL dropped the service's lock after 6 to 17 s,
  since its client pid did not exist in Android's pid namespace; now a keeper process inside the container
  is the client (caps held 240 s). A level switch on a hot phone: the engine restarts a hot device from
  no limit, so a bridge holds each throttled device at its limit through the kernel's user limit until
  the engine is back there.
- 2026-11-30: image `7c8a38d7...`: boot clean; `Hold(4)` from the image kept the caps lifted for 70 s, then
  level 1 and the vendor's caps.
- 2026-11-30: items 23 and 12 (UTDeck's 6.9): the skin stages at 62/66 °C (released below 60/63 °C) and a
  battery guard at 50 °C (below 48 °C) on every device at every level (the maintainer's values);
  `Performance1` version 2 with clock ceilings (`HoldProfile`, `Tables`, `Ceilings`) through the same user
  limits as the bridge; live: all five rule files active as written, a profile set, held and put back.
- 2026-11-30: image `23d2818b...`: boot clean; the engine running the new level 1 (62/66 °C and the
  battery guard) from boot.
- 2026-11-30: item 11: stone's qtmir fix (Lomiri flashing to the wallpaper and crashing with Wine's
  windows) copied: the same package and plugin here, the patched plugin rebuilt byte-identical to
  stone's and put in the overlay; the rootfs build checks the packaged plugin. Image `a57e3a86...`:
  boot clean, Lomiri running the patched plugin.
- 2026-12-02: item 11, Mir's warning on every subsurface frame (UTDeck's P12): `tools/mir1/` builds
  `libmir1server.so.53` from the package's own source with one patch (`5a26e728…`, in the overlay);
  an unpatched build matches the packaged library's symbols; `build-rootfs.sh` checks the packaged one.
- 2026-12-02: item 11's live test: the first try failed on `/run`'s `noexec` (the session ended and came
  back by itself); with the test script fixed, Lomiri ran on the patched Mir and logged 0 lines in 20 s
  of Celeste (1200 before).
- 2026-12-02: image `a88f1c8f...`: the qtmir fix's image plus the patched Mir library, the live-tested
  build; boot clean, Lomiri running on the image's patched Mir and qtmir with no bind mount.
- 2026-12-02: items 19 and 20 (UTDeck's P7), read only: Xwayland is Ubuntu's 23.2.6 with `-shm` from
  UBports' wrapper, started by Mir on the first connection to `:0`; Lomiri takes GPU buffers only as
  `android_wlegl`, the vendor's EGL imports no dma-buf; UBports' focal hybris backend fits 23.2.6's
  backend layer. Proposed: that backend with standard DRI3; the import of Turnip's buffers to be tested
  first.
- 2026-12-02: items 19 and 20, the first phone tests (`gralloc-import-probe.py`, with the maintainer's OK,
  nothing installed): gralloc handles are QTI's (2 fds, 26 ints, `qcom,system`, linear, rows padded to
  64 pixels); a handle built around a `/dev/dma_heap/system` dma-buf, with the server's own metadata,
  imports and works both ways on the GPU. The driver ignores the handle's pitch: a 304-pixel pitch gave
  shifted rows and 2 GPU page faults in the test's own process. So the server must check the pitch.
- 2026-12-02: items 19 and 20, Xwayland with a hybris backend and DRI3 (`tools/xwayland/`, two patches;
  the unpatched build matches the package): in the overlay with `XwaylandShm: false`. Live test (bind
  mounts, removed after, a Lomiri restart): DRI3 1.2 on the GPU, a client's linear dma_heap buffer taken
  and read and drawn both ways, a wrong pitch, a short buffer and UBWC refused, a window composited by
  Lomiri in the right colours, no GPU fault. Found: Xwayland runs until Lomiri stops and ignores SIGTERM.
- 2026-12-02: image `612d5204...` (`ubuntu.img`): the `a88f1c8f...` image's fixes plus Xwayland
  (`6fe3d315...`, root's, mode 755) and the deviceinfo's `XwaylandShm: false`; the wrapper is unchanged.
  Installed: boot clean (no new kind of error against the previous boot; `console-setup.service`
  fails as before). Lomiri's first Xwayland ran the image's file without `-shm`, on the GPU; the DRI3
  probe gave the live test's results, and the two refusals with a pitch or a size now leave their line
  on Xwayland's standard error (the UBWC one is refused before the template, without a line); no GPU
  fault.
- 2026-12-02: items 19 and 20, opaque depth-24 windows (asked from UTDeck): Lomiri blends every
  `android_wlegl` buffer by the sampled alpha; on the phone `RGBX_8888` samples opaque but takes no
  glamor upload, and gralloc refuses QTI's `BGRX_8888`. `xwayland-0003`: window buffers of depth-24
  windows are `RGBX_8888`, depth-24 DRI3 buffers are copied rather than flipped. Xwayland `9c7cc4f5...`
  in the overlay. Live test in windowed and phone mode (bind mount, removed after): a client buffer
  with alpha 0.2 showed the wallpaper on today's image and pure colours with the fix, copied and
  presented; no GPU fault. Found: Lomiri aborts when an X11 client dies at its first window (Mir 1.8.3).
- 2026-12-02: image `3f6be1ed...` (`ubuntu.img`): the `612d5204...` image's contents with Xwayland
  `9c7cc4f5...` (patches 0001 to 0003, root's, mode 755); Mir `5a26e728...` and the deviceinfo's
  `XwaylandShm: false` unchanged. Installed: boot clean (no new kind of error against the previous
  boot; `console-setup.service` fails as before), the image's Xwayland and Mir on disk, X11 back on
  `:0`, no GPU fault.
- 2026-12-02: items 19 and 20, opaque windows without copies (UTDeck's optimization C): `mir1-0002`
  (a hardware buffer the opaque region covers reports no alpha and samples alpha 1; Mir
  `c4dff45c...`) and `xwayland-0004` (rootless depth-24 windows marked opaque, their client buffers
  flipped again; Xwayland `dd538515...`), both in the overlay; qtmir unchanged. Live test in phone mode
  (bind mounts, a Lomiri restart): a client buffer of the window's size with alpha 0.2 was flipped
  every frame, copied or flipped in pure colours, the DRI3 probe unchanged, no GPU fault.
- 2026-12-02: image `bada4daa...` (`ubuntu.img`): the `3f6be1ed...` image's contents with Mir
  `c4dff45c...` (patches 0001 and 0002, root's, mode 644) and Xwayland `dd538515...` (patches 0001 to
  0004, root's, mode 755); the deviceinfo's `XwaylandShm: false` unchanged. Installed: boot clean
  (no new kind of error against the previous boot; `console-setup.service` fails as before), the
  image's Mir and Xwayland on disk with no bind mount left, X11 on `:0`, no GPU fault.
- 2026-12-02: item 11, P13 (asked from UTDeck): Lomiri aborted when an X11 window that minimized
  itself was brought back (qtmir's assert in `activate()`): qtmir recorded "minimized" as the state to
  restore to. `qtmir-0003` in qtmir's server library (`46b1afe7...`, now built and shipped by
  `tools/qtmir/`; the packaged library's exported symbols), asserts kept as in UBports' package. Live
  test (bind mount, a Lomiri restart, on `:1` after UTDeck's abort at 20:40): a window minimizing itself
  at every focus loss came back three times from the switcher, Lomiri kept running.
- 2026-12-02: image `67923212...` (`ubuntu.img`): the `bada4daa...` image's contents with qtmir's server
  library `46b1afe7...` (`qtmir-0003`, root's, mode 644); the QML plugin `9f37c44d...`, Mir
  `c4dff45c...` and Xwayland `dd538515...` unchanged. Installed: boot clean (no new kind of error
  against the previous boot; `console-setup.service` fails as before), the image's library on disk
  with no bind mount left and mapped by Lomiri, X11 back on `:0`, no GPU fault.
- 2026-12-02: items 19 and 20, a landscape X screen (asked from UTDeck): Lomiri's `Shell.qml` hands its
  orientation to qtmir (`patches/lomiri/0002`), qtmir passes it on to Mir and places fullscreen
  windows by it (`qtmir-0004`, `519190c4...`), and Mir tells Xwayland its outputs are turned while
  Lomiri is landscape and makes screen-sized X11 windows fullscreen (`mir1-0003`, `6995bb94...`);
  Xwayland unchanged. Live test (bind mounts, Lomiri restarts): the X screen 2780x1264 sideways,
  following each turn; a borderless screen-sized window fullscreen at 2780x1264 with taps reaching
  every edge. Found: GPU read faults in Lomiri when the first X11 window is fullscreen at creation
  (avoided: Mir requests the state after creation); Mir 1.8.3 drops a fullscreen state set before
  mapping.
- 2026-12-02: image `d06696b4...` (`ubuntu.img`): the `67923212...` image's contents with Mir
  `6995bb94...` (`mir1-0001` to `0003`), qtmir's server library `519190c4...` (`qtmir-0001` to
  `0004`) and QML plugin `2ac27622...` (the same code as before, a new build ID), all root's, mode
  644, and the patched `Shell.qml` (`5fe42c34...`); Xwayland `dd538515...` unchanged. Installed:
  boot clean (no new kind of error against the previous boot; `console-setup.service` fails as
  before), Lomiri on the image's Mir and qtmir with no bind mount left, no new QML warning (the
  `PanelState` and `OrientedShell.qml:310` lines are the image's own), X11 on `:0`, no GPU fault.
- 2026-12-02: items 19 and 20, P14 (asked from UTDeck): an X11 game's fullscreen undone at its start.
  The cause, read with a new X-side watcher while Desk Job started: Mir's `attach_wl_surface()`
  wrote back a stale copy of the window's state over the game's request (`mir1-0004`, `7768ed43...`,
  also honouring a `_NET_WM_STATE` set before mapping); then Lomiri's saved state, the race UTDeck
  read (`qtmir-0005`, `735ab781...`: the shell's first state does not undo a client's own fullscreen,
  nor its resizes for a second after). Live (bind mounts, Lomiri restarts): Desk Job fullscreen in 6
  of 6 starts, the last 3 played into the level with no GPU fault.
- 2026-12-02: image `5006d032...` (`ubuntu.img`): the `d06696b4...` image's contents with Mir
  `7768ed43...` (`mir1-0001` to `0004`) and qtmir's server library `735ab781...` (`qtmir-0001` to
  `0005`), both root's, mode 644; the QML plugin `2ac27622...`, `Shell.qml` `5fe42c34...` and
  Xwayland `dd538515...` unchanged. Installed (2026-12-03, a boot at midnight): Lomiri on the image's
  Mir and qtmir with no bind mount left, no new QML warning, X11 on `:0`, no GPU fault. Failed units:
  `console-setup.service` as before, and `dpkg-db-backup.service` and `logrotate.service`, the two
  daily timers, which ran because the boot crossed midnight and fail every midnight on the read-only
  root (they did on 2026-12-02 too: "Read-only file system", and no `/var/log/syslog` to rotate); no
  other new kind of error.
- 2026-12-03: items 19 and 20, Morph closing at its first page since image `612d5204...`: Chromium in
  Qt WebEngine took its X11 pixmap path from Xwayland's DRI3 and aborted. `patches/lxc-android-config/0001`
  adds `--display=none` to `QTWEBENGINE_CHROMIUM_FLAGS`. Live (the session's environment in memory,
  restored): Morph runs on UBports' gralloc path with `DISPLAY=:0`, Notes' Qt 5 WebEngine page as
  before, no GPU fault. Morph's smoothness measured: Chromium idle, its free-running 60 Hz timer
  against the 120 Hz panel makes the judder; Morph's Qt 6 plugin reports 60 Hz.
- 2026-12-03: image `cddddcbf...` (`ubuntu.img`): the `5006d032...` image's contents with
  `/etc/profile.d/qtwebengine-gpu.sh` patched (`patches/lxc-android-config/0001`, `493c2931...`, root's,
  mode 644); Mir `7768ed43...`, qtmir's server library `735ab781...`, the QML plugin `2ac27622...`,
  `Shell.qml` `5fe42c34...` and Xwayland `dd538515...` unchanged. Sent over ssh on the USB network
  (adb had gone offline at a USB suspend at 02:28 and not come back; the reboot brought it back).
  Installed (2026-12-03): boot clean (no new kind of error against the previous boot;
  `console-setup.service` fails as before), the session's `QTWEBENGINE_CHROMIUM_FLAGS` ending in
  `--display=none` with `DISPLAY=:0`, Lomiri on the image's Mir and qtmir with no bind mount, X11 on
  `:0`, no GPU fault. Morph works (the maintainer); its start this boot without an abort.
- 2026-12-03: items 19 and 20, the Qt 6 `ubuntumirclient` plugin with item 3's patch
  (`tools/qtubuntu/build.sh` builds both plugins; Qt 6 `677ac933...`, Qt 5 unchanged `a4c48278...`), and
  `tools/build-rootfs.sh` stopping on a different packaged plugin. Live (a tmpfs bind mount, detached
  after Morph's start; Morph's AppArmor profile refuses code from `/tmp`): Morph's Qt step 8.33 ms
  instead of 16.67; Chromium's timer stays at 60 Hz, scrolling unchanged.
- 2026-12-03: image `54951bbe...` (`ubuntu.img`; `userdata-ut.img` `c3a22399...`): the `cddddcbf...`
  image's contents with the Qt 6 `ubuntumirclient` plugin `677ac933...` (root's, mode 644); the Qt 5
  plugin `a4c48278...`, `qtwebengine-gpu.sh` `493c2931...`, Mir `7768ed43...`, qtmir's server library
  `735ab781...`, the QML plugin `2ac27622...`, `Shell.qml` `5fe42c34...` and Xwayland `dd538515...`
  unchanged. To check after its reboot: Morph's log "Animation Driver: using vsync: 8.33 ms" with no
  overrides, Morph and the other Qt 6 apps starting on `ubuntumirclient`. Sent over ssh on the USB
  network, which was at `10.42.0.1`, port 22 this time (the phone's host key checked against the
  saved one with `HostKeyAlias`). Installed (2026-12-03): the image's files in place, no bind mount,
  Lomiri on the image's Mir and qtmir, X11 on `:0`, no GPU fault; no new kind of error against the
  previous boot except ofono's "enum_devices_reply: no battery detected", a start-up race with UPower
  seen in earlier boots too (UPower shows the battery). Failed units: `console-setup.service` as
  before, and `usb-moded-tethering.service`: USB tethering, switched on during the previous boot (the
  USB network's `10.42.0.1`), was started again by usb-moded and stopped while starting when the
  development mode (`giuliac-usb-dev`) took over; the USB network is back at `10.15.19.82`. Morph,
  launched once with only the scene-graph log on: "Animation Driver: using vsync: 8.33 ms", no
  plugin fallback, no abort.
- 2026-12-03: items 19 and 20, Qt WebEngine rebuilt from the installed package's source
  (`tools/qtwebengine/`, patches 0001 and 0002): Chromium's frame timer at the screen's rate. Live (the
  library bind-mounted from tmpfs while one Morph ran, then removed): BeginFrame every 8333 us, the
  page at 120.0 frames a second, 98 % of Qt's frames one refresh apart (41 % before), no abort, no GPU
  fault. The library (`117d855c...`) is in `out/qtwebengine/`, built locally (not in git);
  `tools/build-rootfs.sh` puts it in the image and stops if it is missing or the packaged library
  changes.
- 2026-12-03: image `70992933...` (`ubuntu.img`; `userdata-ut.img` `ad657157...`): the `54951bbe...`
  image's contents with Qt WebEngine's core library `117d855c...` (root's, mode 644; the `.so.6` link
  unchanged); the Qt 6 plugin `677ac933...`, the Qt 5 plugin `a4c48278...`, `qtwebengine-gpu.sh`
  `493c2931...`, Mir `7768ed43...`, qtmir's server library `735ab781...`, the QML plugin
  `2ac27622...`, `Shell.qml` `5fe42c34...`, Xwayland `dd538515...` and the resource packs unchanged.
  To check after its reboot: Morph and Notes (Qt 5 WebEngine, not changed) open pages; Morph's page
  at 120 frames a second; no abort, no GPU fault. Sent over ssh on the USB network (`10.15.19.82`).
  Installed (2026-12-03): the image's files in place (Qt WebEngine's core library `117d855c...`), no
  bind mount, Lomiri on the image's Mir and qtmir with no restart, X11 on `:0`, the session's Chromium
  flags with `--display=none`, no GPU fault, no new kind of error against the previous boot; failed
  units: `console-setup.service` as before. Morph, opened by the maintainer, running on the new library
  with its four `QtWebEngineProcess` children, no abort, no Chromium `FATAL`, no core dump.
  Measured (2026-12-03, three runs of the scroll test, the library from the image): Chromium's
  BeginFrame every 8333 us in each, the page's frames 107.1, 109.8 and 110.1 a second (median 8.3 ms;
  95 to 123 of about 1050 intervals one refresh late), against 120.0 with no late frame in the tmpfs
  test. The late frames are the page's own: 15 to 32 main-thread frames over 8 ms, all painting
  (`ProxyMain::BeginMainFrame` median 1.4 to 1.95 ms against 0.96 ms in the tmpfs test), with no
  page faults (0 to 4 major faults per process) and the CPUs 95 % idle. Sampled in the third run: the
  renderer's main thread on the small cores (0, 1) and the middle ones (5, 6), and every cluster at
  or near its lowest clock (medians 556, 614, 499 and 672 MHz against maxima of 2266 to 3302): 1 to 2
  ms of work every 8.3 ms is too little load for WALT to raise the clocks, so painting a new section
  sometimes misses the refresh. Not the library's doing (the tmpfs test ran the same file); the CPU
  clocks while scrolling are a separate item (Android raises them on touch through its power HAL,
  which nothing does here; scripted DevTools input would not reach it either).
  Found: adbd crashed (SIGSEGV, 15:36:00) during one of the test's adb calls; systemd restarted it,
  but its USB function was unmounted on the way, the gadget detached from the USB controller (`UDC`
  empty, "USB_STATE=DISCONNECTED"), and the new adbd waits for a bind that does not come ("timed out
  while waiting for FUNCTIONFS_BIND"), with usb-moded still reporting `giuliac_dev`. adb and the USB
  network were gone; the test finished over Wi-Fi (ssh on port 22, the same host key). A replug of the
  cable (the maintainer) brought the gadget back, in usb-moded's `rndis_adb` mode (tethering, the phone
  at `10.42.0.1`). Why adbd crashed is not known yet.
- 2026-12-03: items 19 and 20, P15 (asked from UTDeck): lower resolutions for X11 games. Xwayland
  (`xwayland-0005`, `e8593637...`) offers modes of the screen's shape (1184x540, 1576x720, 1896x864,
  1976x900) and the fake ones, and without `wp_viewporter` scales a window in its game's mode to the
  output itself (fitted, with bars for another shape; pointer and touch mapped). Mir (`mir1-0005`,
  `f83c989f...`) keeps a fullscreen X11 window at its game's mode's size, as desktop window managers do
  with `_XWAYLAND_RANDR_EMU_MONITOR_RECTS`. Live (bind mounts over image `70992933...`, one Lomiri
  restart, `x11-mode-test.py`): 1576x720 filled the screen, taps on its corners right; 1920x1080 with
  bars of 266 pixels; turns followed; no GPU fault. Both in the overlay; the bind mounts stay until the
  next reboot (the maintainer's choice).
- 2026-12-03: image `c64c9b22...` (`ubuntu.img`; `userdata-ut.img` `c73ee764...`): the `70992933...`
  image's contents with Xwayland `e8593637...` (`xwayland-0001` to `0005`, root's, mode 755) and Mir
  `f83c989f...` (`mir1-0001` to `0005`, root's, mode 644); Qt WebEngine's core library `117d855c...`,
  the Qt 6 plugin `677ac933...`, the Qt 5 plugin `a4c48278...`, qtmir's server library `735ab781...`,
  the QML plugin `2ac27622...` and `Shell.qml` `5fe42c34...` unchanged. To check after its reboot: no
  bind mount left, Lomiri on the image's Mir, Xwayland on `:0` from the image's file, the resolution
  list with the four shaped modes (`x11-mode-test.py` without a mode), no GPU fault. Sent over ssh on the USB
  network, at `10.42.0.1`, port 22 (usb-moded's `rndis_adb` mode since the replug).
  Installed (2026-12-03, a boot at 17:41): the image's files in place (Xwayland `e8593637...`, Mir
  `f83c989f...`, qtmir's server library `735ab781...`, Qt WebEngine's core library `117d855c...`), no
  bind mount left, Lomiri and Xwayland (`:0`, without `-shm`) on the image's files, no GPU fault. The
  resolution list, read upright: 22 modes, the screen's 1264x2780 then 540x1184, 720x1576, 864x1896
  and 900x1976 (the shaped modes turned) and the fake ones that fit. The USB network back at
  `10.15.19.82` in the development mode. Failed units: `console-setup.service` as before, and
  `usb-moded-tethering.service`, started again from the previous boot's tethering mode and stopped
  when the development mode took over (as after image `54951bbe...`). One new kind of error against
  the previous boot, not in the six before it either: PulseAudio's "Found duplicated D-Bus path" for
  the Bluetooth adapter and its paired devices, at the moment bluetoothd started (17:49:35) while
  PulseAudio was already asking it for them; a start-up race, with PulseAudio and its Bluetooth
  modules running and Bluetooth active afterwards. Unrelated to P15.
- 2026-12-03: items 19 and 20, P17 (asked from UTDeck): a picture smaller than its fullscreen window.
  Desk Job sets no RandR mode at its lower sizes; it presents a smaller swapchain into its screen-sized
  window, which Present copied 1:1 into the top left corner. Xwayland (`xwayland-0006`, `91156847...`)
  now scales such a picture to the window with P15's scaling (two copied Presents smaller than a window
  covering its output, at 0,0, start it; a Present of the window's size ends it and flips again); input
  stays in the window's coordinates. Live (Xwayland bind-mounted over image `c64c9b22...`'s, one Lomiri
  restart, `x11-present-scale-test.py` with DRI3 frames): 1576x720 filled the screen, 1920x1080 with bars
  of 266 pixels, flips before and after; P15's RandR path unchanged; no GPU fault. In the overlay; the
  bind mount stays until the next reboot (the maintainer's choice).
- 2026-12-03: image `8bdc2a4e...` (`ubuntu.img`; `userdata-ut.img` `f9f1f2eb...`): the `c64c9b22...`
  image's contents with Xwayland `91156847...` (`xwayland-0001` to `0006`, root's, mode 755); Mir
  `f83c989f...`, qtmir's server library `735ab781...` and Qt WebEngine's core library `117d855c...`
  unchanged. To check after its reboot: no bind mount left, Xwayland on `:0` from the image's file,
  `x11-present-scale-test.py` scaling 1576x720 ("presented 1576x720" in Lomiri's journal), no GPU fault.
  Sent over ssh on the USB network, at `10.15.19.82`, port 8022 (the development mode), its checksum
  checked on the phone.
  Installed (2026-12-03, a boot at 19:42): Xwayland `91156847...` from the image, Mir `f83c989f...` and
  qtmir's server library `735ab781...` as before, no bind mount left. Xwayland started on `:0` (without
  `-shm`) from the image's file at the first client; the resolution list, read upright, 22 modes as after
  `c64c9b22...`. `x11-present-scale-test.py`, held sideways (the maintainer's OK): 60 flips, then 299
  copies at 1576x720 scaled ("presented 1576x720 to 2780x1264 at 0,0"), then 1 copy and 89 flips; taps in
  the screen-sized window's coordinates. No GPU fault. Failed units: `console-setup.service` only. No new
  kind of error against the six boots before. The USB network at `10.15.19.82` in the development mode.
- 2026-12-06: items 19 and 20, P16 (asked from UTDeck): fingers on UTDeck's touch controls go to its input
  helper from Xwayland (`xwayland-0007`); live-tested in rounds with a stand-in helper; the lookup made
  whole-screen at the maintainer's choice; in the overlay (`66163a00...`).
- 2026-12-06: image `17b04117...` with Xwayland `66163a00...` (P16); sent over USB (checksum checked on the
  phone).
- 2026-12-06: boot check of `17b04117...`: Xwayland from the image, no new error kind, no GPU fault; taps
  reach X11 windows as before with no helper running.
- 2026-12-07: item 12, P19 (asked from UTDeck): `Performance1` version 3 puts a caller's processes in
  KGSL's "background" while a game runs (`GpuBackground`, `GpuForeground`); live-tested with a test GL
  process and memory pressure (199.5 MB pushed out, only once kswapd struggled; all back at the game's
  end); immediate reclaim not possible with the vendor's driver; in the overlay (`da0ecfa6...`).
- 2026-12-07: item 12, P19 ask 2, the maintainer's choice of a kernel change: `kernel/patches/0010`
  adds `/proc/sys/vm/shrink_module` (one module's shrinkers run once as kswapd); built, symbol lists
  identical to the release's; the service asks KGSL to reclaim through it (`65a778ec...`). Not on the
  phone: it needs `boot_a` flashed (no RAM boot on this phone).
- 2026-12-07: the maintainer flashed the test kernel (`boot.img` `e0923ab4...`) to `boot_a`. Boot
  check: the same 518 modules, no new error kind, no GPU fault. P19 live: an idle background process
  had 199.5 MB pushed out within 3 s of `GpuBackground`, with no memory pressure; a drawing one took
  its memory back at its next frame; all back when the game ended.
- 2026-12-07: kernel commit `101ab54c2109` pushed to the fork's `giuliac-ut`; `tools/fetch-inputs.sh`
  pinned to it; kernel `6.1.175-halium-g101ab54c2109` (`boot.img` `79d58985...`, symbol lists
  unchanged); image `b3ca51e8...` with the service and the four modules rebuilt for that kernel;
  sent over USB (checksum checked on the phone).
- 2026-12-07: installed by the maintainer, `boot_a` flashed with `79d58985...`; boot check clean
  (the same 518 modules, the four rebuilt modules loaded, `Performance1` version 3, no new error kind,
  no GPU fault).
- 2026-12-07: items 19 and 20, P18 and its addition (asked from UTDeck): a rootful Xwayland with an
  app id from `XWAYLAND_APP_ID`, fullscreen without a viewport, and its window shown and hidden by
  `_XWAYLAND_SHOWN` (`XWAYLAND_HIDDEN`), a close from Lomiri only hiding it (`xwayland-0008`);
  live-tested as a second X server beside Lomiri's; found that a rootful screen has only the X server's
  generic Present (copies, 60 Hz, shown or hidden); in the overlay (`590527b3...`).
- 2026-12-07: image `d79fc655...` with Xwayland `590527b3...` (P18); sent over Wi-Fi (checksum checked on
  the phone).
- 2026-12-07: boot check of `d79fc655...`: Xwayland from the image (Lomiri's `:0` on it), no new error
  kind, no GPU fault.

## Sources

- What UTDeck needs: [stage6-new-phone.md](stage6-new-phone.md)
- stone's display work: `stone-ut/docs/roadmap-hardware-2.md` item 11 (120 Hz), `roadmap-release.md`
  item 16 (cutouts)
- UTDeck's measurements and plans: `UTDeck/docs/ut-deck/stage3.3-wine-base.md` (wineserver cost),
  `stage4.10-game-round.md` (the Nothing Phone (1)'s numbers), `stage5.2-frame-limiter.md`
- Wine 10.16 with NTSync: https://www.gamingonlinux.com/2025/10/wine-10-16-released-with-fast-synchronization-support-using-ntsync/,
  https://phoronix.com/news/Wine-10.15-With-NTSYNC
- NTSync outside the kernel tree: https://aur.archlinux.org/packages/ntsync-dkms,
  https://github.com/fldlqu/ntsync-dkms
- vela: https://github.com/zrprod9-cmyk/vela (README, `npu/README.md`, `LICENSING.md`)
- UBports' Xwayland with libhybris: https://gitlab.com/ubports/development/core/hybris-support/xwayland-hybris;
  Droidian's glamor: https://github.com/droidian/glamor-hybris
