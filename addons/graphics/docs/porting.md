# Porting guide: the graphics addon on another phone

For people who maintain an Ubuntu Touch port, or want to try the addon on a phone nobody has tried yet. What the
addon does, and how to install and remove it, is in its [README](../package/README.md). Commands for the build
computer start from the repository's root.

## Does it fit your phone?

You need **Ubuntu Touch 24.04-2.x** on a 64-bit phone with **Qualcomm's Adreno GPU** and its Android kernel driver
(KGSL). The addon has three parts, and each needs a little more than the one before:

| Part | Needs | If your phone differs |
| --- | --- | --- |
| **Drivers** (`install.sh`): Vulkan and OpenGL for programs you start with `gpu-run` | Adreno 6xx, 7xx or 8xx. Kernel 5.4 or later is known to work | Kernel 4.x has never been tried. It may work; `gpu-check` says so |
| **Display libraries** (`--compositor`): smoother Lomiri, crash fixes, the refresh rate slider | exactly the library files of a release the addon was built for: now **24.04-2.x stable, version 3** | each library that differs stays the system's own. [Build for your version](#build-for-another-ubuntu-touch-version) |
| **X11 on the GPU** (`--x11`) | the display libraries, and seven files that all have to match | if one differs, none of the seven is used |

If your port replaces one of these files itself (Mir, qtmir, the Qt platform plugins, Xwayland), its file differs from
UBports', and the addon leaves that part alone.

### What has been tried

| Phone | GPU, kernel | Drivers | Display libraries | X11 |
| --- | --- | --- | --- | --- |
| OnePlus Ace 5 | 750, 6.1 | these files | these files, from memory | these files, from memory |
| Redmi Note 12 5G (`stone`) | 619, 5.4 | the same source, in other builds | the same fixes, in daily use | no |
| Nothing Phone (1) | 642L, 5.4 | **installed** | **installed**, with the refresh rate slider | **installed** |

The installer, the start at boot and the check of the system's files have run on one phone, the Nothing Phone (1)
(24.04-2.x stable, version 3, on 2026-12-23), and on a computer in UBports' own system. The way back after two failed
boots has only run on the computer. **You may be the first with your phone.** Read "If the screen stays black" in the
README before you begin.

## Try it, one part at a time

1. **Look first; this changes nothing.** On the phone, in the unpacked folder:

   ```sh
   uname -r; cat /sys/class/kgsl/kgsl-3d0/gpu_model; echo
   grep -E "^(VERSION_ID|PRETTY_NAME)" /etc/os-release
   sudo system-image-cli -i               # channel and version
   sudo sh install.sh --check --x11
   ```

   The last command names every group of files and says either "fits this system" or what is different.
2. **Drivers:** `sudo sh install.sh`. It ends with `gpu-check`, whose lines should start with OK or INFO.
3. **Display libraries:** `sudo sh install.sh --compositor`, restart, **unlock the phone once**. The unlock tells the
   addon that the screen works. Then use the phone for a while: scroll, turn it, lock and wake it, open the camera and
   the browser, and move the refresh rate slider if there is one.
4. **X11:** only when step 3 is fine: `sudo sh install.sh --x11`, restart, unlock. Then `gpu-check --x11`, an X11 program,
   the same program sideways, and the browser again.

At any point `sudo /userdata/ut-graphics-addon/bin/compositor status` says what is used and why not, and
`journalctl -b -u "ut-graphics-addon*"` has what was done at this start.

## When something does not work

| What you see | Why | What to do |
| --- | --- | --- |
| `another version than it was made for` | your system has a newer or changed file | [build for your version](#build-for-another-ubuntu-touch-version) |
| `something is mounted over ... already` | your port shows its own file there | decide which one you want; the addon does not cover it |
| `off: the last 2 boots ...` | two starts ended before anyone unlocked the phone | if the screen was fine, `compositor on`. If it was black, please report it |
| `MISSING  Vulkan` | the driver does not know the GPU, or the kernel is too old for it | send `gpu-check`'s output |
| `WARN  X11: no DRI3` | Ubuntu Touch's own X server is running | expected without `--x11`; `gpu-run --x11-copy` works around it |
| X11 programs do not start, and the journal has `glamor hybris: refusing a ... client buffer: pitch ...` | your GPU's Android driver lays pictures out in another way than Turnip | `install.sh --no-x11`, and report the whole line. [More below](#x11-the-pitch) |
| no refresh rate slider | one rate only; or the maker's display program has no such service; or the page differs | `compositor status` has a line `refresh rate:` with the reason |

### X11: the pitch

The pitch is the distance in memory from one row of a picture to the next. Android's memory service (gralloc) and Turnip have to
choose the same one, or the X server would read beside the picture. It therefore refuses pictures whose pitch is not
gralloc's. On the Adreno 750 both round a row up to 64 pixels. If your phone's line shows two different pitches, your GPU
follows another rule: the numbers in that line, with your GPU's model, are what is needed to add it.

`tools/phone-debug/xwayland-dri3-probe.py` in this repository tests this without a game. It takes no more than Python
on the phone.

### Device settings that matter

- `XwaylandShm: true` in your port's device file keeps the X server off the GPU, also with `--x11`.
- On Adreno 6xx only, the addon doubles the load that the GPU's clock control sees (`mod_percent` 200), because its
  clock stayed too low while Lomiri scrolled. This was measured on the 619. If your phone gets warmer or loses battery
  faster, please report it.

## Build for another Ubuntu Touch version

The display libraries are copies of UBports' own files, built from the same commits with our changes. So each needs
building again when UBports releases a newer one. Everything runs on an x86-64 Linux computer with **Docker**; you
need no phone. A full build takes a few minutes on a fast computer, longer the first time.

1. **Get the version's root filesystem** and unpack it. For a phone on UBports' channels, this file lists the parts of each version:
   `https://system-image.ubports.com/24.04-2.x/arm64/android9plus/stable/CODENAME/index.json`. Of the newest entry
   with `"type": "full"`, take the `rootfs-....tar.xz`:

   ```sh
   mkdir rootfs && tar -xf rootfs-....tar.xz -C rootfs --exclude='*/dev/*'    # the system is in rootfs/system
   ```

2. **Record what it has.** Choose a name for the version:

   ```sh
   addons/graphics/compositor/release.sh 24.04-2.x-stable-4 rootfs/system
   git diff --no-index addons/graphics/compositor/releases/24.04-2.x-stable-{3,4}.lock
   ```

   If only the `#` line differs, the addon fits already, and you can delete the new file.
3. **Build, and compare with the system's files:**

   ```sh
   addons/graphics/compositor/build.sh out/ut-graphics-addon/comp
   addons/graphics/compositor/compare.sh out/ut-graphics-addon/comp rootfs/system
   ```

   `compare.sh` must not say `MISSING`. With two versions recorded it also says "another version" for the files of the other
   one; that is expected.
4. **If a patch no longer applies,** the build stops and names it. See what changed upstream. The fix may be in there
   already: then drop the patch. Otherwise adapt it; its text says what it is for. For a new Xwayland or Mir version, the
   sums of the source archives in `build.sh` have to be updated too.
5. **Make the package and test it.** The tests play installing, starting, failed starts and removal in your version's real system:

   ```sh
   addons/graphics/build.sh VERSION
   D=out/ut-graphics-addon/ut-graphics-addon-VERSION
   addons/graphics/tests/test_package.sh $D rootfs/system
   addons/graphics/tests/test_compositor.sh $D rootfs/system
   addons/graphics/tests/test_rate.sh $D rootfs/system
   ```

   They run arm64 programs, so the computer needs `qemu-user` with binfmt (Ubuntu and Debian: `sudo apt install
   qemu-user-static` or `qemu-user-binfmt`). `PART=1`, `2` and so on runs a part of the last two.

The sums make sure that a wrong build is never used. A version that was not recorded simply keeps its own files.

**Versions other than 24.04-2.x:** the drivers may work, but `install.sh` refuses. The display libraries belong to Mir 1, which
UBports is leaving behind after 24.04-2.x, so they will not carry over.

## In a port's own image

You can put the files into your image instead of installing them: the ones in `compositor/files/`, at the places that
`compositor/sets/` names (three columns: the sum of the file it replaces, its own sum, the path). Take a set whole or not at all, and
`x11` in place of `mir1` and `qtmir`, not beside them. Let your image's build stop if the first sum does not match.
`tools/build-rootfs.sh` in this repository does that for the OnePlus Ace 5.

An image has no way back from a black screen like the addon's, so try the addon on your phone first.

## Report

Good or bad, a report helps the next person. Please include:

- the phone, its Ubuntu Touch channel and version, and `uname -r`;
- the output of `gpu-check` (with `--x11` if you use it) and of `compositor status`;
- what you did, what you saw, and what you expected;
- for a black screen or a crash: `journalctl -b -1 -u "ut-graphics-addon*"`, and the last lines of `journalctl -b -1`.

**Read the logs before you post them.** The whole journal can hold phone numbers, names of networks and places. The
outputs of `gpu-check` and `compositor status` hold nothing personal.
