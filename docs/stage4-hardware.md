# Stage 4: hardware

Started 2026-11-26, after stage 2 ([stage2-rootfs.md](stage2-rootfs.md)). One item at a time, in
the order below; each gets its own section with goal, what is seen, planned steps,
implementation notes and events, as in stone's `roadmap-hardware.md` and `roadmap-hardware-2.md`,
which are the reference for every item.

Rules (roadmap D7): live tests on the phone first, fixes into the repository after; nothing is
written to the phone without the maintainer's OK at that moment; hardware values (charging,
thermal, audio levels, display) stay at the vendor's. The phone is updated without a wipe with
`tools/update-rootfs.sh`; the A/B boot is marked successful at every boot.

Done when ([roadmap.md](roadmap.md), stage 4): every row of UBports' feature matrix (stone's
`roadmap-release.md` item 9 lists the IDs) is either working or has a recorded reason.

## Where it stands (2026-11-26)

From stage 2 and the maintainer:

| Area | State |
| --- | --- |
| Display, touch, GPU, 120 Hz | working (60/120 Hz switch: stage 3) |
| Keys (power, volume) | working |
| **Audio** | playback, recording, calls on earpiece and speaker; USB earphones for all of them; Bluetooth calls (live) (item 3); call uplink choppiness to watch |
| **Cameras** | front and rear, photos, video, flash; Flashlight switch; 1080p60 and 4K60 video on the rear camera; hardware video decoding (item 7) |
| **Charging** | charging indicator, battery percentage; time estimates fixed (UPower patch) (item 9); no offline charging mode (the phone boots on a charger, as on ColorOS) |
| Wi-Fi | working (ssh over Wi-Fi); stays connected with the screen off (Wake-on-WLAN) (item 11) |
| **Suspend** | the phone suspends with the screen off, Wi-Fi and Bluetooth on, and wakes for traffic (item 11) |
| USB | networking, ssh and adb (`giuliac_dev`, development images); MTP and MTP with adb (item 18, 2026-12-04); back by itself after an unplug or an adbd crash (item 19, 2026-12-05, live test) |
| Storage | userdata grown to the whole partition (stage 2) |
| **Baseband** | modems, IMEIs, SIM, 5G data, VoLTE calls with sound and ringback, SMS, MMS (Wi-Fi on or off) work (item 1); other call audio routes, SIM 2 open |
| **Bluetooth** | adapter, toggle, flight mode, earbuds (media) and keyboard work (item 2); call audio over Bluetooth: item 3 |
| **Haptics** | vibration and keyboard feedback through the vendor's HAL (item 4) |
| **Fingerprint** | enrollment, lock screen unlock, also with the screen off, haptic feedback (optical under-display sensor; key agreement, illumination helper, biometryd main, Lomiri patch) (item 6) |
| **AppArmor** | the system profiles load (cache-wipe helper's failure ignored); D-Bus and socket mediation in the kernel (item 10) |
| **Sensors** | rotation, proximity; light sensor readings, automatic brightness, compass, GNSS (first fix in 32 s outdoors), XTRA assistance (item 5) |
| **Alert slider** | ring, vibrate, silent (item 8) |
| **IR emitter** | works through the vendor's HAL; `giuliac-ir` to send codes (item 8) |
| **NFC** | reads tags (bank card: ISO-DEP Type 4A/4B); patched nfcd binder plugin and libncicore (item 8) |

## Order

1. Baseband: modem, SIM, IMEI, calls, SMS, data, VoLTE, MMS (Fizz, Canada; stone's notes for the
   same carrier).
2. Bluetooth (moved ahead of audio on 2026-11-26: much of the audio testing needs Bluetooth
   devices).
3. Audio beyond the speaker: earpiece, microphones, call audio, headsets.
4. Haptics.
5. Sensors and rotation, proximity, GNSS.
6. Fingerprint (`biometryd`).
7. Cameras: flash, video, hardware video decoding.
8. The alert slider, IR, NFC.
9. Charging: battery percentage, offline charging (read only, never configured).
10. Power: deep sleep, battery life, thermal profiles; AppArmor.

Items 11 to 17 were added as they came up; item 18 (MTP) on 2026-12-04; item 19 (USB lost until a
mode change) on 2026-12-05.

## 1. Baseband

Goal: ofono sees the modem and the SIM; Settings shows the IMEI and the operator; calls, SMS and
mobile data work on Fizz; then VoLTE and MMS.

What is seen (the maintainer, 2026-11-26): Settings shows no IMEI at all.

What stone needed, for the same carrier on a HIDL radio (stone's `roadmap-hardware.md` item 5):
`OfonoPlugin: binder` in deviceinfo; `etc/ofono/binder.conf` with one entry per slot; the
Qualcomm extension plugin for IMS; a stub `INetd` on hwbinder, because the vendor's `netmgrd`
waits for netd and qcril's data module never initialises without it; and the Fizz APN (the apndb
picked Vidéotron's).

Planned steps:
1. Read-only: ofono's journal and modems, the radio HALs and `qcrild` in the container, the
   radio interface generation (this vendor's radio is AIDL), the ofono binder plugin's version and
   configuration.
2. Separate "the modem did not come up" from "ofono never reached it".
3. Then SIM state, IMEI, registration; then data (netd, APN), calls, SMS; then IMS.

Implementation notes (2026-11-26):
- ofono 1.29 (`ofono-sailfish`) runs, `ofonod-wrapper` loads "RIL binder transport plugin" (our
  `OP5D2BL1.yaml` has `OfonoPlugin: binder`), but `org.ofono.Manager.GetModems` returns **no
  modem**, and ofono logs nothing about the radio.
- There is no `/etc/ofono/binder.conf` and no `binder.d/`: the plugin runs on its defaults, which
  are HIDL `android.hardware.radio@1.x::IRadio` on `/dev/hwbinder`.
- This vendor's radio is **AIDL** on `/dev/binder`: `android.hardware.radio.{data,messaging,
  modem,network,sim,voice}.IRadio*/slot1` and `slot2`, plus `IRadioConfig/default`, and
  Qualcomm's own (`IImsRadio/imsradio0` and `1`, `IQcRilAudio`, `IQtiRadioStable`, ...). The
  daemons run in the container: `vendor.qcrild` and `vendor.qcrild2` (one per SIM slot),
  `qti-modem-daemon-0` and `-1`.
- `ofono-binder-plugin` 1.1.33 with `libgbinder-radio` 1.6.6 speaks AIDL (`InterfaceType`, the
  AIDL interface names are in the plugin). `ofono-binder-plugin-ext-qti` 0.0.1 (2026-11-13) is
  installed too, for later (IMS).
- UBports' Pixel 9 port (AIDL radio, Samsung) uses `Device=/dev/binder`, `InterfaceType = aidl`,
  one group per slot. The Pixel 6a port has HIDL and uses `/dev/hwbinder`.
- Written: `overlay/system/etc/ofono/binder.d/giuliac.conf` (AIDL on `/dev/binder`, slots
  `/ril_0` and `/ril_1` as on stone). Live test without a new image:
  `tools/phone-debug/test-ofono-binder-conf.sh` bind-mounts a copy of `/etc/ofono` with the file
  over `/etc/ofono` until the next reboot and restarts ofono (needs sudo).

Live test (2026-11-26, the maintainer ran `test-ofono-binder-conf.sh` with sudo): **both modems
came up**, `/ril_0` and `/ril_1`, each with its IMEI (ofono's `Serial`), revision `Q_V1_P14`
(the baseband stage 0 read). Read as phablet over D-Bus:
- `/ril_0`: SIM present, ICCID `8930250025...`, MCC/MNC 302/500 (Fizz); **registered on NR**,
  network 302/490 "Fizz", strength 0x34; packet data attached, roaming not allowed.
- `/ril_1`: no SIM (the slot is empty).
- Data contexts provisioned from the apndb as on stone: Vidéotron's `media.ng` (internet), an
  `xcap` MMS/XCAP context and `ims`. Set `/ril_0/context1` to `Name=Fizz`,
  `AccessPointName=mobile.bm`, `Protocol=dual` over D-Bus (ofono keeps this per IMSI in the
  persistent `/var/lib/ofono`), then `Active=true`: **"Operation failed"**, no rmnet interface. On
  stone this was qcril's data module never initialising (no netd); to read in the container's
  log.

Development images now give phablet sudo without the passcode
(`overlay-devel/system/etc/sudoers.d/90-giuliac-devel`, 0440, checked with `visudo -c`; the
maintainer's OK of 2026-11-26), so live tests can run unattended. Image with it and
`binder.d/giuliac.conf`: `ubuntu.img` `8f4a48ca...`, `userdata-ut.img` `a7b2f574...`, sent with
`tools/update-rootfs.sh`.

Why data failed (2026-11-26, the container's logcat, read with sudo):
- ofono's activation ends in qcril's "Unexpected data call status 4100": DSI (Qualcomm's data
  services library, which qcril and imsd use for every data call) was never initialised. imsd
  logged the same ("dsi_get_data_srvc handle returned NULL so wait for dsi_init_cb").
- On stone the holdup was netmgrd waiting for netd. This vendor has no netmgrd; its
  successor is **nicmd** (`vendor.nicmd`, the network interface connection manager), and it was
  in a restart loop: "CANNOT LINK EXECUTABLE /system/vendor/bin/nicmd: library
  libcom.android.tethering.connectivity_native.so not found: needed by
  /vendor/lib64/libnicm_modemproxy.so". That library belongs to Android's Tethering module
  (the `com.android.tethering` APEX, a separately updated system package), which the Halium 16
  image does not carry.
- `libnicm_modemproxy.so` uses only three of its functions, all at symbol version
  `LIBCONNECTIVITY_NATIVE`: `AConnectivityNative_blockPortForBind`, `..._unblockPortForBind` and
  `..._unblockAllPortsForBind`. On Android they ask the connectivity service to keep ports free
  for the modem. Nothing on Ubuntu Touch binds those ports in that way, so success is the right
  answer.
- Other messages that are not the cause: `cnd` and `dpmd` wait for
  `vendor.qti.data.nwmgr.INwMgr` (absent on crDroid too); init's "service netd not found".

Fix, part 1: a stand-in library. `tools/stubs/connectivity_native.c` with the version script
`connectivity_native.map`, built with the AOSP clang for Android arm64 (no libc needed: the
functions return 0). It goes to `/odm/lib64`, the first directory of the vendor linker
namespace's search path (`/linkerconfig/ld.config.txt`: `/odm/lib64`, then `/vendor/lib64`),
through the Halium overlay: `usr/share/halium-overlay/odm/lib64/.halium-overlay-dir` makes
`mount-halium-overlay` mount an overlayfs over it, which can add new files. Not `/vendor/lib64`:
an overlayfs there would read the lower directory without its submounts, and so undo the
`/dev/null` binds on `lib64/hw/gralloc.default.so` and `gralloc.common.so`. `/odm` is its own
partition with no submounts, and `mount-halium-overlay.service` runs after
`mount-android-partitions.service`. Live test: the same overlayfs mount by hand; the container saw
the file at once, and nicmd started and stayed up.

Next blocker: nicmd then waited for `android.system.net.netd.INetd/default`, the AIDL successor
of the HIDL netd interface stone's stub serves ("Waited one second for ..."; servicemanager
could not start it lazily). Halium runs no netd.

Fix, part 2: `usr/libexec/giuliac/netd-stub.py` (python3-gbinder 1.3.1 with libgbinder 1.1.52,
both in the image), as stone's `netd-stub.py`, for AIDL on `/dev/binder`:
- Transaction codes read from the vendor's own client, `/vendor/lib64/android.system.net.netd-V1-ndk.so`
  (the proxy methods' `AIBinder_transact` calls): 1 `addInterfaceToOemNetwork`, 2
  `addRouteToOemNetwork`, 3 `createOemNetwork`, 4 `destroyOemNetwork`, 5
  `removeInterfaceFromOemNetwork`, 6 `removeRouteFromOemNetwork`, 7
  `setForwardingBetweenInterfaces`, 8 `setIpForwardEnable`; interface version 1, hash
  `df6b978ed394ebbb7970a8d4110e4b29c9b8736b`.
- Every reply is an AIDL reply: exception code 0, then the return values. `createOemNetwork`
  returns the `OemNetwork` parcelable (non-null marker, size 16, int64 handle, int32 mark; layout
  from `OemNetwork::readFromParcel`), with stone's values (`(netId<<32)|0xfacade`,
  `netId|0x30000`).
- Binder stability, a level every binder object carries (a client refuses an object below its
  own level). Tried live, in this order: **vintf** was refused by servicemanager ("Could not find
  android.system.net.netd.INetd/default in the VINTF manifest": the Halium image declares only
  the HIDL netd), although libgbinder reported success; **system** registered, but nicmd refused
  every call ("Cannot do a user transaction on a system stability binder
  (android.system.net.netd.INetd) in a vendor stability context"); **vendor** works:
  servicemanager asks for a manifest entry only for vintf objects, and vendor clients accept it.
  If a later servicemanager wants a declaration anyway, the way out is vintf plus a manifest
  fragment through the Halium overlay.
- `giuliac-netd-stub.service` (`multi-user.target.wants`), as stone's: `DefaultDependencies=no`,
  after `lxc-android-config.service`, before `ofono.service`, user radio. It waits for
  `/dev/binder` (`$$i`, since systemd expands `$i` itself) and registers again if servicemanager
  restarts. The live test ran it from `/run` as a transient unit (`systemd-run`), since radio
  cannot read phablet's home.

Result (live, 2026-11-26): after a restart of `vendor.nicmd` (it still held the refused system
binder), nicmd called `createOemNetwork` (netId 100) and `addInterfaceToOemNetwork`, and DSI came
up at once: imsd brought up its IMS PDN (`rmnet_data1`, IPv6 only). qcril did not need a restart.
Then `/ril_0/context1` `Active=true`: **mobile data works**. `rmnet_data2` got
`10.116.116.140/29` on `mobile.bm` (IPv4 only, as on stone: Fizz grants no IPv6 on the internet
PDN), and `ping -I rmnet_data2 1.1.1.1` answered 3 of 3 (40 to 134 ms). Wi-Fi kept the default
route. NetworkManager showed `ril_0` as disconnected, since ofono was driven directly; the
Settings path is for the maintainer.

Fix, part 3: the Fizz APN for a new SIM or a fresh userdata. As stone: `tools/apndb-prefer-mvno.py`
(stone's) runs in `tools/build-rootfs.sh` on the root filesystem's own
`lineageos-apndb/apns-conf.xml`, keeps the four Fizz entries for 302/500 (`mvno_type=gid`,
`mvno_match_data=55`, with those attributes removed: `mobile.bm`, `ims`, `sos`, `xcap`) and drops
Vidéotron's four; output `/usr/share/giuliac/apns-conf.xml`, used through
`ofono.service.d/zz-giuliac-apndb.conf` (`OFONO_SYSTEM_APNDB_PATH`). Only a SIM without saved
contexts is provisioned, so this phone keeps the context set by hand above; a Vidéotron SIM would
get Fizz's APNs.

Image (2026-11-26) with parts 1 to 3: `ubuntu.img` `5736fed6...`, `userdata-ut.img`
`5f7f2018...`. The stub library and the apndb are built into the generated overlay
(`out/rootfs/extra`), so the image check compares them too.

After the reboot (2026-11-26, image `5736fed6...`): all of the above came up by itself. The stub
registered at 5.3 s of boot and nicmd called `createOemNetwork` at 9.4 s. **The maintainer: 5G
mobile data works** (Wi-Fi off, Settings). VoLTE and VoNR do not; 3G calls connect but have no
sound.

### IMS (VoLTE, VoNR)

What is seen (2026-11-26):
- Without an extension, ofono has an `IpMultimediaSystem` interface that never registers.
  `ofono-binder-plugin-ext-qti` (0.0.1, in the image) speaks the AIDL
  `vendor.qti.hardware.radio.ims.IImsRadio` on `/dev/binder` too (its strings, and the source,
  UBports `ofono-binder-plugin-ext-qti` `71b9d41`, kept in `third_party/reference`).
- Written: `overlay/system/etc/ofono/binder.d/qti.conf`, `extPlugin = qti` in `[Settings]`, as
  stone's. Live test with `test-ofono-binder-conf.sh`: the extension connects to `imsradio0`,
  reads the registration state, asks for registration ("Setting registration state 1",
  `requestRegistrationChange` answered), and gets "QtiRadioRegInfo state:32 ... error_code:2" back,
  over and over. `Registered` stays false.
- That "state 32" is a parse error in the extension, not a state (the states are 0 to 3): this
  vendor's `IImsRadioResponse.getImsRegistrationStateResponse(int token, ErrorCode,
  RegistrationInfo)` (`vendor.qti.hardware.radio.ims-V12-ndk.so`) has an error code before the
  parcelable, which the extension reads as the parcelable's non-null marker. So every field is one
  off: 32 is the parcelable's size (an empty `RegistrationInfo` is exactly 32 bytes), the real
  state is 2 (NOT_REGISTERED), and the error code was not 0. The indication
  `onRegistrationChanged(RegistrationInfo)` has no error code and parses right. To report
  upstream; not the reason IMS stays unregistered.
- The vendor's `ims_rtp_daemon` (IMS media) restarts in a loop: "qpNetSetReadFds - DataD IPC
  socket not available", then "SingoConfig::Init() FATAL error cannot recover: Unable to get
  DPLConfig" (`lib-imsqimf.so`). The IMS PDN itself is up (imsd, `rmnet_data1`, IPv6). On this
  chip SIP registration runs in the modem, so this may be a consequence rather than the cause.
- The modem's carrier configurations (MBN files, copied to `/data/vendor/modem_config`) include
  `OPLUS_EXP/NA/Commercial/Videotron` (Fizz runs on Vidéotron's network) and Bell, Rogers, Telus.
- OnePlus registers its own IMS extension, `vendor.oplus.hardware.ims.IImsStable/OplusImsRadio0`
  and `1`. qcril's radio log is nearly empty (its debug logging is off).
- `qti.conf` is in the repository and the next image.

Result: **IMS registered** with `qti.conf` alone, only later than first read. ofono restarted with
it at 316 s of uptime; the extension's requests kept getting NOT_REGISTERED (the misparsed
replies above) until the modem's own indication at 458 s: "state:1 radiotech:16", REGISTERED
over LTE (`QTI_RADIO_TECH_LTE` is 16, `NR5G` 22), with the SIM's IMS identity. ofono:
`Registered=true`, `VoiceCapable=true`, `SmsCapable=true`. So the "no VoLTE" seen first was
registration not finished yet; ims_rtp_daemon's restart loop did not stop it. The maintainer
then made and received calls (2026-11-26) with the status bar on 5G the whole time; qcril
reported `call_type=LTE` to the audio HAL. With IMS on LTE while data shows 5G, the network is 5G
non-standalone (NR data on an LTE anchor), so these are VoLTE calls, not VoNR.

The maintainer on Android (crDroid): kept on 4G, data and calls work; with 5G but no VoNR,
outgoing calls work but incoming ones sometimes fail (no fallback from 5G to 4G); PixelIMS
(VoNR on, 5G kept) fixed that. Not seen on Ubuntu Touch, consistent with non-standalone here
(an incoming call needs no fallback). VoNR (IMS over NR standalone) is not tested; to look at if
incoming calls ever fail on 5G.

### Call audio

What is seen (2026-11-26): `audiosystem-passthrough-qti.service` (a PulseAudio user unit; it
passes qcril's call state, such as `vsid=...;call_state=2`, to the audio HAL) **exits at every
start** (status 2). It knows only the HIDL `vendor.qti.hardware.radio.am@1.0::IQcRilAudio` on
`/dev/hwbinder`; this vendor serves the AIDL `vendor.qti.hardware.radio.am.IQcRilAudio/slot1` and
`slot2` on `/dev/binder` (vendor VINTF manifest). Its `ExecCondition`
(`check-for-iqcrilaudio`, a grep for "IQcRilAudio") passes either way. So the HAL never hears
that a call started. audiosystem-passthrough upstream is archived and has no AIDL mode.

The speaker already works through the vendor HAL inside PulseAudio (`module-droid-card`, card
`droid_card.primary` with the `voicecall` profile), so unlike stone (whose HAL could not load)
the standard Ubuntu Touch call path should work once qcril reaches the HAL.

Fix: `usr/libexec/giuliac/qcrilam-bridge.py` (python3-gbinder) does what audiosystem-passthrough's
qti mode does, for the AIDL interface:
- The interface, read from `/vendor/lib64/vendor.qti.hardware.radio.am-V1-ndk.so`:
  `IQcRilAudio` (qcril) 1 `setRequestInterface(IQcRilAudioRequest)` returns an
  `IQcRilAudioResponse`, 2 `setError`; `IQcRilAudioRequest` (ours) 1 `queryParameters(int token,
  String)`, 2 `setParameters(int token, String)`; `IQcRilAudioResponse` (qcril) 1
  `queryParametersResponse(int, String)`, 2 `setParametersResponse(int, AudioError)`, AudioError
  an int32. Version 1, hash `7807b67b5d557d9479da5c0f34c525bf48aaec90`.
- For each slot: hands qcril a request object (vendor stability, as the netd stub), keeps the
  response object, and answers every request through PulseAudio's private D-Bus socket
  (`$XDG_RUNTIME_DIR/pulse/dbus-socket`, `/org/sailfishos/audiosystempassthrough`,
  `org.SailfishOS.AudioSystemPassthrough.set_parameters` and `get_parameters`, as
  audiosystem-passthrough's `dbus-comms.c`).
- python-gbinder 1.3.1's `add_registration_handler` fails ("no attribute 'registration_func'"), so
  the bridge looks for qcril's service every 2 s until it is there, and again after it dies.
- `usr/lib/systemd/user/giuliac-qcrilam-bridge.service` (`pulseaudio.service.wants`, `PartOf`
  PulseAudio, as audiosystem-passthrough-qti), and a drop-in that skips
  audiosystem-passthrough-qti (`ExecCondition=/bin/false`).

Live test (2026-11-26): run as phablet, the bridge connected to both slots, and qcril at once asked
`queryParameters(isCRSsupported)`, which went through PulseAudio to the vendor HAL and came back
as `isCRSsupported=0`. The path works both ways. Running as the transient unit
`giuliac-qcrilam-test` until the next reboot, for a call test.

Result (2026-11-26, the maintainer): **calls have sound**, both directions, outgoing and incoming
(earpiece; USB and Bluetooth headsets, speaker switching untested). The bridge's log for a call:
`setParameters(vsid=297816064;call_state=2;call_type=LTE;crs_call=false)` when it became
active, `call_state=1` when it ended, each answered "ok" by the HAL. (297816064 is 0x11c05000, the
Qualcomm voice session ID of the first subscription.)

### Ringback tone left on, and the USB mode lost (2026-11-26, image `83c07671...`)

What is seen (the maintainer): after the reboot calls work, but the phone kept playing a dialing
tone through the answered call and after the hang-up; the volume keys changed its volume. adb
did not work after this boot, and later the USB network went away too.

The tone:
- PulseAudio had a stream "indtone" from `tonegend` (Ubuntu Touch's tone generator, media role
  `phone`, hence the volume keys) and ofono had no call.
- `lomiri-telephony-service-handler` is ofono's VoiceCallAgent: ofono calls its
  `RingbackTone(bool)`, and it starts or stops tonegend (`com.Nokia.Telephony.Tones`
  `StartEventTone`/`StopTone`).
- ofono's log for the outgoing VoLTE call has two `IImsRadioIndication.onRingbackTone`
  indications, values read from their payloads: 2 at 35.2 s, 1 at 36.6 s, then none.
- First reading, wrong: with the extension's comment ("INVALID = 0, START = 1, STOP = 2") that
  was STOP then START with no STOP after, and the fix tried was a guard
  (`ringback-guard.py`, a user unit calling tonegend's `StopTone` when an ofono call became
  active or ended). The maintainer's second call showed the real pattern: **no tone while the
  far end rang, the tone from the answer on**. Reversed, not missing.
- The timing of that call, against the IMS call states in ofono's log: ALERTING at 738.5 s,
  **2 at 739.5 s** (the far end rings), **1 at 746.79 s**, ACTIVE at 746.9 s. So this vendor's
  `ToneOperation` (vendor.qti.hardware.radio.ims V12; the library has no names for it) is
  INVALID = 0, **STOP = 1, START = 2**. The extension's AIDL handler (added in `96933a8`) starts
  on `tone == 1`. The HIDL interface it replaced carried a bool, which is why stone never saw
  this.
- Fix: `tools/patch-qti-ringback.py` changes the one comparison in the installed
  `qtibinderpluginext.so`, `cmp w3, #0x1` at 0x9260 into `cmp w3, #0x2` (one byte), checking the
  input (`5e779869...`, ofono-binder-plugin-ext-qti 0.0.1 as in the root filesystem) and
  printing the output's SHA-256 (`e0af73d8...`). `tools/build-rootfs.sh` applies it to the root
  filesystem's own copy and puts the result in the generated overlay. The same change in
  source, for upstream: `patches/ofono-binder-plugin-ext-qti/0001-qti_radio_ext_aidl-ringback-tone-START-is-2-STOP-is-1.patch`
  (rebuilding the package for arm64 needs a build setup this repository does not have yet).
  The guard is dropped: it was the answer to the wrong reading.
- Live test: the patched copy bind-mounted over the plugin, ofono restarted. The first try put
  the copy in `/run`, which is `noexec`: "failed to map segment from shared object", so ofono ran
  without the extension ("Unknown extension plugin 'qti'"; IMS registered by the modem, but
  `VoiceCapable` stayed false). From `/userdata` it loaded: connected to `imsradio0` and `1`,
  IMS registered with voice and SMS after 130 s.

- Two more calls had **no tone at all**, with the radio now sending START (2) while ringing and
  STOP (1) before the answer. Recorded with `dbus-monitor` (system bus: `org.ofono.VoiceCallAgent`
  calls; session bus: tonegend's interface) and a PulseAudio stream logger: ofono made no agent
  call at all. The cause was the live test: `lomiri-telephony-service-handler` registers its
  VoiceCallAgent with ofono once ("registered on modem /ril_0"); after each ofono restart it logged
  "oFono appeared on D-Bus" but never registered again, so ofono had no agent to tell. An
  upstream weakness in telephony-service (only after ofono restarts or crashes), noted, not
  fixed here.
- After restarting the handler (registered again on both modems): **the tone plays while the far
  end rings and stops at the answer**, the maintainer, 2026-11-26. That call had no voice: the
  restarted handler did not switch PulseAudio to the `voicecall` profile and the earpiece (the
  boot-time one did, "Setting PulseAudio card 'droid_card.primary' profile 'voicecall'"), and
  logged Telepathy objects that no longer existed. Another side effect of the restarts; the test
  that counts is the image after a clean boot.
- Image with the patched plugin and without the guard: `ubuntu.img` `fbe128c5...`,
  `userdata-ut.img` `292dbc1f...` (the plugin's SHA-256 as the live test's, `e0af73d8...`). To
  check after its reboot: a call has ringback while ringing, none after the answer, and voice
  both ways.
- Result (the maintainer, 2026-11-26, after installing `fbe128c5...` and a reboot): **the tone
  plays while the far end rings, stops at the answer, and voice works**. Ringback: done.

The USB mode (usb-moded's journal):
- At 134 s the OnePlus charger supply (`oplus_mms/wired/usb`) read `online: 1 -> 0`, type
  `USB -> Unknown`, while the cable stayed in (this computer saw the phone come back at once as
  charging only, the empty mass storage function usb-moded uses for `charging_only`). The battery
  had just reached 100 % ("Full"): charging paused, and the supply reported offline. usb-moded
  took it for an unplug: `giuliac_dev -> charging_only`, adbd stopped.
- usb-moded received no event when it read online again: sysfs says `online=1` (and the UCSI
  Type-C supply, and `typec/port0-partner` exists), but usb-moded still thinks the cable is out,
  mode `undefined`; System Settings' `set_mode rndis_adb` at 175 s was refused ("requested while
  not connected to pc").
- Next: choose a cable source that stays on through a full-charge pause (usb-moded's udev
  power supply). A logger (`giuliac-cable-log`, until the next reboot, `/run/giuliac-cable.log`)
  records each change of the three candidates and the UDC state.

adb, separately: at 8.4 s of this boot adbd got `FUNCTIONFS_ENABLE` and 14 ms later
`FUNCTIONFS_DISABLE` (usb-moded's switch from charging_only to giuliac_dev re-enumerated the
gadget), dropped the connection and never got another enable; USB networking and ssh on 8022
worked. Not seen on earlier boots: a race at boot, to look at with the USB fix.

### MMS (2026-11-26)

What is seen (the maintainer): SMS works both ways (over IMS); MMS fails both ways. nuntium's log:
"Starting upload of ... m-send.req to http://media.videotron.com with proxy :0", then
"m-send.conf ResponseStatus ... is 0" and `PermanentError`; downloads "Starting download of
http://mms.engv.ca/... with proxy :0", then "Download issues".

The same leftover state as on stone (stone's `roadmap-hardware.md`, "MMS sending: what broke it"):
- `/ril_0/context1` (Fizz, `mobile.bm`) still had `MessageCenter=http://media.videotron.com` from
  the first provisioning with Vidéotron's `media.ng` (`type=default,mms`): setting the APN by
  hand above changed only `Name`, `AccessPointName` and `Protocol`. No `MessageProxy`.
- A second context from that provisioning, "Videotron MMS and XCAP over iWLAN" (`xcap`, type
  `mms`).
- The generated apndb (`/usr/share/giuliac/apns-conf.xml`) is right for a new SIM: Fizz
  `mobile.bm`, `mmsc="http://mms.mobile.bm"`, `mmsproxy="mmsproxy.mobile.bm"`, `mmsport="80"`,
  `type="default,mms,supl"`. Only this phone's saved contexts were stale.

Fix, part 1 (on the phone over D-Bus as phablet, saved by ofono per IMSI; stone's part 1):
context1 deactivated, `MessageCenter=http://mms.mobile.bm`, `MessageProxy=mmsproxy.mobile.bm:80`,
`Preferred=true`, activated again (ofono then gives it `Settings.Proxy`); the Vidéotron MMS
context (`/ril_0/context2`, checked by name first) removed. context1 came back on `rmnet_data3`
(10.118.169.59, gateway .60, carrier DNS 10.208.36.186 and 10.208.37.47); ping through it
answers; NetworkManager shows `ril_0` connected; nuntium's `preferredContext` is context1.

Fix, part 2 (in the image), for MMS while Wi-Fi is up, stone's part 2 with giuliac names:
`usr/libexec/giuliac/mms-route.py` (stone's `mms-route.py`, unchanged but for the paths),
`giuliac-mms-route.service` (`multi-user.target.wants`),
`etc/NetworkManager/dnsmasq.d/20-giuliac-mms.conf` (`hostsdir=/run/giuliac-mms`) and
`usr/lib/tmpfiles.d/giuliac-mms.conf`. It adds `/32` routes over the context's interface for the
carrier DNS and for the MMS proxy and MMSC (resolved through the carrier DNS), and serves those
names to NetworkManager's dnsmasq. Not tried live: that needs NetworkManager's configuration
bind-mounted and NetworkManager restarted, and the restarts in the ringback tests showed what
live restarts cost; the image is the test. This image has python3-dbus 1.3.2 and NetworkManager's
dnsmasq, as stone's.

The maintainer's test with Wi-Fi off (2026-11-26): still failed, now one step further. nuntium
used the right MMSC and proxy ("Starting upload ... to http://mms.mobile.bm with proxy
mmsproxy.mobile.bm:80"), and lomiri-upload-manager failed with `HostNotFoundError`: there was **no
default route at all**. Cycling context1 through ofono had left NetworkManager out of step
(stone's note, the same): `ril_0` "connected", the context back up on a new interface
(`rmnet_data3`), but no route or DNS from NetworkManager, so mobile data was down from part 1 on.
`sudo nmcli dev disconnect ril_0` then `connect ril_0` (NetworkManager activates the context
itself): default route via 10.118.169.60 on `rmnet_data4`, `mms.mobile.bm` and
`mmsproxy.mobile.bm` resolve through the carrier DNS to 10.208.106.64 and .65 (as on stone),
`ping 1.1.1.1` answers. Lesson: change ofono contexts with mobile data off in Settings, or
reconnect through NetworkManager afterwards.

Image with part 2: `ubuntu.img` `bb4a9345...`, `userdata-ut.img` `fdf2b27f...`. To check after its
reboot: the service logs routes over the context's rmnet interface and writes
`/run/giuliac-mms/mms-hosts`; with Wi-Fi on, a picture sent and one received.

MMS with Wi-Fi on, after the reboot into `bb4a9345...` (the maintainer: Wi-Fi off works before and
after the image; Wi-Fi on still fails, SMS works):
- At boot the service did its job: at 23 s routes over `rmnet_data2` (gateway 10.116.112.193)
  for the carrier DNS (10.208.36.194, 10.208.37.45 this time) and the MMS addresses
  (10.208.106.64, .65), and the hosts file; names resolve with Wi-Fi on.
- By the time of the Wi-Fi-on test the four routes were gone from every table. The maintainer had
  switched Wi-Fi off for the first test (NetworkManager: Fizz default at 141 s) and on again
  (Wi-Fi default at 166 s); NetworkManager reconfigured `rmnet_data2` and removed the routes it
  had not added. The service re-checks only on ofono signals and every 10 minutes, and a Wi-Fi
  switch is no ofono signal. Stone's test passed with routes added while Wi-Fi was already up.
- The Wi-Fi-on attempt itself left nothing in nuntium's log (it may have been in the minute Wi-Fi
  came up); to see in the next test.
- Restarting the service put the routes back at once.
- Change to `mms-route.py` (the only difference from stone's but the paths): also re-check on
  NetworkManager's `StateChanged` (the manager's and each device's), and every 15 s check the
  installed routes with `ip route` only (no DNS) and put back what is missing.

Results (2026-11-26):
- The maintainer, with the routes back (service restarted): **MMS works both ways with Wi-Fi on**.
  With Wi-Fi off it works too (before and after the image). MMS: done.
- The changed `mms-route.py`, run live in place of the image's (transient unit), with Wi-Fi
  switched off and on by `nmcli radio wifi`: NetworkManager removed the routes twice; at 629.9 s
  the service put them back on NetworkManager's state change, at 646 s the 15 s check found
  them missing again ("routes missing, putting them back") and restored them. All four in place
  afterwards, Wi-Fi the default route.
- Image with the changed service: `ubuntu.img` `a7c8cf39...`, `userdata-ut.img` `4f9545b0...`, sent.
- After installing it and rebooting (the maintainer): MMS works with Wi-Fi switched off and on.

To check after the reboot:
1. `/odm/lib64/libcom.android.tethering.connectivity_native.so` exists (host and container),
   `vendor.nicmd` is running, `giuliac-netd-stub.service` logged the registration and
   `createOemNetwork`.
2. The maintainer: Wi-Fi off, mobile data on in Settings; a web page loads; the indicator shows
   the network type.
3. Then calls and SMS; then IMS (VoLTE), MMS (stone's single `mobile.bm` context with the MMS
   center, and the carrier DNS routes).

Image (2026-11-26) adding `binder.d/qti.conf`, `qcrilam-bridge.py` with
`giuliac-qcrilam-bridge.service` and the audiosystem-passthrough-qti drop-in: `ubuntu.img`
`83c07671...`, `userdata-ut.img` `a6204cfa...`. To check after its reboot: the bridge runs as
phablet's user unit and logs both slots connected; audiosystem-passthrough-qti is skipped, not
failed; IMS registers by itself (may take minutes); a call has sound.

Still open in item 1 (updated 2026-11-26): call audio on other routes (speaker, USB,
Bluetooth: items 2 and 3), the second SIM slot, USB cable detection at full charge and the adb
start race (section "Ringback tone left on, and the USB mode lost"), the upstream reports (the
IMS extension's reply parsing and ringback values, telephony-service's agent after an ofono
restart).

## 2. Bluetooth

Goal: BlueZ has a powered adapter; it scans, pairs and connects; audio devices (A2DP for media,
HFP for calls), input devices (controllers, keyboards) work; the address stays the same across
boots; the Settings toggle turns it off and on.

How it works on Halium (stone's `roadmap-hardware.md` item 6): the Android Bluetooth HAL runs in
the container and owns the chip. `bluebinder` connects to the HAL over binder and gives its HCI
traffic to the Linux Bluetooth stack through a virtual HCI device, `/dev/vhci` (HCI: the
Host Controller Interface, the command and event protocol between a Bluetooth host and its
controller chip). BlueZ (`bluetoothd`) then drives that device like any adapter, and PulseAudio's
bluez modules do the audio.

What is seen (the maintainer, 2026-11-26): Bluetooth is completely dead.

On the phone (2026-11-26):
- `/dev/vhci` does not exist. `bluebinder.service` is in a restart loop (counter past 3150):
  "Failed to open /dev/vhci device", systemd `Error: 19 (No such device)`, result `protocol`.
  The HAL side is fine: bluebinder logged "Connected to HIDL bluetooth service".
- `bluetooth.service` (BlueZ 5.85) is running, with no adapter.
- The kernel has `CONFIG_BT_HCIVHCI=m`, but the stock modules on `system_dlkm`
  (`lib/modules/android16-6.1/`) include `bluetooth.ko`, `btqca.ko` and `hci_uart.ko`, not
  `hci_vhci.ko`: Android does not use it. The stock `bluetooth.ko` is loaded by 3.7 s into the
  boot, before the container starts (5.4 s).
- `rfkill`: `bt_power` (the chip's power driver), not blocked.
- PulseAudio already loads `module-bluez5-discover` (`profile=a2dp_sink headset=auto
  enable_msbc=false`, the fake SCO sink and source) and `module-bluetooth-policy`.

Fix: our kernel build already makes `hci_vhci.ko` (`out/kernel/drivers/bluetooth/`).
- Its vermagic is the running kernel's (`6.1.175-halium-g401c752bf56d`).
- It imports 54 versioned symbols. The 8 from `bluetooth.ko` (`hci_register_dev`,
  `hci_recv_frame` and so on) have the same checksums as the stock `bluetooth.ko`'s exports,
  and the other 46 match the running kernel's `Module.symvers`. Our build's `bluetooth.ko` and
  the stock one export identical checksums. (Checked by reading `__versions` and `__kcrctab`.)
- `tools/build-rootfs.sh` copies it, debug info stripped (550 KB to 41 KB), to
  `/usr/lib/modules/giuliac/hci_vhci.ko`. It refuses to build if the module's vermagic is not
  the kernel release of `out/kernel`, the same build `boot.img` is made from. So a new kernel
  means a new root filesystem.
- `giuliac-vhci.service` (wanted by `bluebinder.service`, before it, after
  `lxc-android-config.service`) waits up to 30 s for `/sys/module/bluetooth`, then `insmod`s it.
  Skipped if `/dev/vhci` already exists.

Live test (2026-11-26, the module pushed to `/home/phablet` and loaded by hand):
- `insmod` returned 0, `/dev/vhci` appeared (`10, 137`). The next bluebinder start: "Turning
  bluetooth on", "Bluetooth binder initialized successfully", "Successfully initialized vhci
  bluetooth"; the service is active.
- `hci0`: bus Virtual, Qualcomm (29), HCI and LMP 5.4, name "OnePlus Ace 5", class Phone /
  Smart phone, `UP RUNNING`. BlueZ: powered, pairable. A second rfkill switch `hci0` appeared.
- The address the controller reports is `persist.vendor.service.bdroid.bdaddr` byte-reversed,
  as on stone (the HAL stores it that way). To watch: stone's address changed after some days
  (stone `roadmap-hardware-2.md` item 13).
- A 12-second scan found 10 devices, LE and BR/EDR.
- The stripped copy, swapped in for the full one (bluebinder stopped, `rmmod`, `insmod`,
  bluebinder started): same result.
- Image with `hci_vhci.ko` and `giuliac-vhci.service`: `ubuntu.img` `af62878c...`,
  `userdata-ut.img` `57f6adda...` (module 41080 bytes, mode 0644, and the unit's link in
  `bluebinder.service.wants`, both checked in the image); sent, checksum matched on the phone.

### First start after a cold boot (2026-11-26, image `af62878c...`)

What is seen (the maintainer): after the reboot, Bluetooth stays "not discoverable", and the
toggle turns itself off a few seconds after it is switched on.

From the journal of that boot:
- `giuliac-vhci.service` loaded the module at 5.36 s; bluebinder started at 5.42 s and created
  its device (7.46 s), then asked the HAL to start the chip ("Turning bluetooth on").
- 8.15 s: btpower powers the chip off and on; the HAL loads the firmware.
- 9.48 s: `Bluetooth: hci0: Opcode 0x0c03 failed: -110`. When a new HCI device is registered,
  the kernel powers it on at once, starting with HCI Reset (opcode 0x0c03), and waits 2 s for
  the answer. bluebinder holds the command until the HAL is up ("delaying writing host command
  to controller until bt is up").
- 10.57 s: the HAL is up ("Bluetooth binder initialized successfully"), 3.1 s after the
  request. bluebinder passes on the held Reset; the answer cannot be delivered ("Writing packet
  from HAL to vhci device failed: No such device or address"), because the device is down.
- bluebinder then waits for the device to come up (`check_bt_state`, an idle callback, so a
  full CPU core) until systemd's `TimeoutStartSec=60` kills it at 67.6 s (58.9 s of CPU). The
  restart at 68.9 s works: the chip is still powered (retention) and the HAL answers in 13 ms.
- `bluetooth.service` is ordered after bluebinder, so BlueZ only started at 67.7 s. At 30.8 s,
  Settings' Bluetooth page logged "Could not register agent with BlueZ service as the agent
  manager is not available!": the toggle and "not discoverable" are this minute without
  BlueZ.

Reproduced live by restarting the HAL (`stop` and `start vendor.bluetooth-1-1-qti` in the
container, which makes the next start cold) before starting bluebinder. The HAL took 2.08 s
(Reset timed out 130 ms earlier), then 1.87 s (worked), then 2.04 s (timed out): it is a race
right at the kernel's 2 s. Not seen on stone, whose HAL is faster. Upstream bluebinder 1.0.21
has no change here.

Fix, first attempt: `hciconfig hci0 up` once the HAL is up. The device came up with its
address and bluebinder reported ready, but BlueZ had no controller ("No default controller
available"). The kernel announces a controller to BlueZ (mgmt "Index Added") only when its
first power-on (`hci_power_on`) succeeds, not on a later `HCIDEVUP`.

Fix: restart bluebinder instead. Its stop closes the HAL, which leaves the chip in retention,
so the new start registers a new device against a warm chip.
- `usr/libexec/giuliac/bt-hci-retry.py` with `giuliac-bt-hci-retry.service` (wanted by
  `bluebinder.service`, `PartOf` it, not ordered after it): follows the current bluebinder start
  in the journal (`_SYSTEMD_INVOCATION_ID`). After "Bluetooth binder initialized successfully",
  if a virtual HCI device is down and not initializing within 5 s, it runs `systemctl restart
  --no-block bluebinder`, at most 3 times per boot (`/run/giuliac-bt-hci-retry.count`).
  `SuccessExitStatus=SIGTERM`: the restart stops the helper too.
- Live test (transient copy in `/run`, cold starts as above): the second start timed out the
  Reset; 0.75 s after the HAL was up the helper restarted bluebinder; it was ready 0.3 s later.
  BlueZ: controller powered; `discoverable on` works (`PSCAN ISCAN`).
- The rfkill switch (`rfkill block` and `unblock bluetooth`) blocks `bt_power` and `hci0`;
  bluebinder ignores it (its "global" switch must be named `bluetooth`). Toggle behaviour is
  left to the maintainer's test with BlueZ up.

For upstream (bluebinder): register the vhci device only after the HAL's initialization
callback, or recreate it when the kernel's first power-on failed.

### The toggle and flight mode cut the chip's power (2026-11-26)

What is seen (the maintainer, with the helper above running live): Bluetooth still not
discoverable, also after restarting System Settings.

From the journal: the maintainer turned Bluetooth off (609.7 s) and on (610.2 s). BlueZ then
failed to power the adapter on ("Failed to set mode: Authentication Failed (0x05)", after
`Opcode 0x0c03 failed: -110`), and at 614 s the HAL died (bluebinder: "Remote has died").
- The kernel log at the off: `bt_regulators_pwr: vote off`, `BT-OFF:bt-reset-gpio(318)
  value(0)`. At the on: `vote on`, `BTON: ... Asserting BT_EN to high`.
- Two rfkill switches are of type Bluetooth: `bt_power` (`soc:bt_kiwi`, the vendor's btpower
  driver) and `hci0` (bluebinder's virtual device). Blocking `bt_power` cuts the chip's power.
  Android never uses that switch; the HAL powers the chip through `/dev/btpower`.
- After the unblock the chip is powered but has no firmware, and the HAL still takes it for
  running: the kernel's Reset gets no answer. When the HAL is closed or used next, it gives up:
  `persist.bluetooth.oplus.ssr.reason` = "Unable to wake SOC_Default" (SSR: subsystem restart),
  the HAL process is killed and init restarts it.
- Restarting bluebinder right after the unblock does not help (tried live): the HAL's
  initialization failed ("Bluetooth binder service failed") and it died 2 s later.
- `ayatana-indicator-bluetooth` (`src/killswitch.vala`, `src/bluez.vala`): if it can open
  `/dev/rfkill` read and write, its toggle writes `RFKILL_OP_CHANGE_ALL` for type Bluetooth,
  which blocks both switches; otherwise it sets BlueZ's `Adapter1.Powered`. phablet could write
  it twice over: group `android_input` with 0660 (Halium's `85-android.rules`; phablet is in the
  group), and the seat ACL (systemd's `uaccess` tag).
- Flight mode (urfkill `FlightMode`, as root) also blocks all three switches (tested with
  `busctl`); after it, the adapter stayed unpowered and the HAL had restarted itself.

Fixes:
- `usr/lib/udev/rules.d/72-giuliac-rfkill.rules` removes the `uaccess` tag (before
  `73-seat-late.rules` applies it); `86-giuliac-rfkill.rules` makes `/dev/rfkill` root 0644
  (after `85-android.rules`). The indicator then logs "Can't open /dev/rfkill for use as a
  killswitch backend: Permission denied" and switches BlueZ's `Powered`: BlueZ disconnects the
  links, the HAL and the chip stay up. urfkill, NetworkManager and bluebinder run as root.
  **Correction (2026-11-27, item 14):** the indicator did not fall back; its toggle did nothing
  until its own bug was fixed (item 14). The live test below set `Powered` with `busctl`, not
  through the indicator.
- `usr/libexec/giuliac/bt-power-watch.py` with `giuliac-bt-power-watch.service` (multi-user)
  reads `/dev/rfkill` events for `bt_power`: when it is blocked (or found blocked at start: flight
  mode at shutdown is restored by systemd-rfkill), it stops bluebinder, which closes the HAL;
  when it is unblocked, it waits until the HAL service has kept the same process for 3 s (at most
  30 s), then starts bluebinder, and the HAL loads the firmware again.
- `bt-hci-retry.py`: its limit is now 3 restarts in a row; a successful start clears the count.

Live tests (2026-11-26; udev rules in `/run/udev/rules.d`, the existing ACL narrowed with
`chmod 0644`, the indicator restarted; the scripts from `/run`):
- `Adapter1.Powered` false, then true (what the indicator now does): `bt_power` stayed
  unblocked, powered again at once; a scan afterwards found devices.
- Flight mode on: "bt_power blocked: ... stopping bluebinder", no adapter. Off: "bt_power
  unblocked: waiting for the HAL", bluebinder started 3.3 s later, ready 2 s after that; adapter
  powered.
- Image with all of item 2 so far (`hci_vhci.ko`, `giuliac-vhci`, `giuliac-bt-hci-retry`,
  `giuliac-bt-power-watch`, the two rfkill rules): `ubuntu.img` `266d31b8...`, `userdata-ut.img`
  `5eef91af...`; sent, checksum matched on the phone. It replaces `3dde214a...` (sent before the
  rfkill fixes, not installed).

### Devices (2026-11-26, live state before installing `266d31b8...`)

The maintainer: earbuds (A2DP media) and a Bluetooth keyboard both work. Calls through the
earbuds: no incoming audio in the earbuds, and the earbud microphone reaches the other phone
choppy (stone had the same before its fix).

Journal of that session, from the flight mode test on:
- No HAL death, no bluebinder error, no failed setup (the bluebinder restarts are the tests).
- `bluetoothd`: "Set device flags return status: Invalid Parameters" when the keyboard
  connected (BlueZ asking the controller to let the device wake the host); harmless.
- The call (1327 s): `lomiri-telephony-service-handler` switched the earbuds to
  `handsfree_head_unit` and `droid_card.primary` to `voicecall`, then set `sink.primary_output`
  to port `output-bluetooth_sco`. PulseAudio: `Failed to create output audio patch "primary
  output"->"BT SCO" (22)`. The vendor audio HAL refuses the route to its Bluetooth SCO device
  (SCO: the synchronous link that carries call audio), likely because nothing told it the
  Bluetooth call link is up, which Android's Bluetooth stack does. This is call audio, so it
  goes to item 3 (audio), with the choppy microphone.

### Boot with `266d31b8...` (2026-11-26)

The maintainer: the keyboard reconnected after the reboot by itself. The boot log:
- Right: `/dev/rfkill` is `crw-r--r-- root root`, `uaccess` is no longer in `CURRENT_TAGS`, the
  indicator logs "Can't open /dev/rfkill for use as a killswitch backend"; `giuliac-vhci`,
  `giuliac-bt-power-watch` run; `bt_power` and `hci0` unblocked; adapter powered at 69.9 s.
- Wrong: bluebinder still hung 60 s (54 s of CPU), through a second way the first start fails.
  - 4.78 s: the btpower driver powers the chip on by itself (`BTON: ... bt-reset-gpio(318)
    value(1)`), before the HAL runs.
  - 6.68 s: the HAL's power-on: `bt_configure_gpios: unable to request gpio 318 (-16)` (EBUSY:
    the reset GPIO is held from 4.78 s), `bt_power gpio config failed`.
  - bluebinder: "Bluetooth binder service failed", "Remote has died". The HAL's reason:
    `persist.bluetooth.oplus.ssr.reason` = "Init failed_UART INIT failed" (it could not talk to
    the chip over its serial line). The HAL's power-off on the way out freed the GPIO.
  - The helper waited for "Bluetooth binder initialized successfully", which never came, and
    gave up after its 40 s. The start after systemd's timeout (67.96 s) got the GPIO and worked.
  - The boot with `af62878c...` had the same GPIO error at the HAL's power-on (8.15 s), but the
    HAL got through that time.
- A plain "unblocked" write to `bt_power` without a change does not power the chip (tried); a
  real unblock does, and the HAL's next power-on then gets EBUSY too, but survived it in the
  test (404.9 s).

Fix: `bt-hci-retry.py` also acts on "Bluetooth binder service failed" or "Remote has died"
during the start: it waits until the HAL service has kept the same process for 3 s (at most
20 s), then restarts bluebinder. Same limit, 3 restarts in a row.

Live test (helper from `/run` through a drop-in): the HAL process killed (`kill -9`) 0.8 s into
a cold bluebinder start. "Remote has died" at 503.6 s; the helper restarted bluebinder at 509.3 s
(after init restarted the HAL); that start ran into the 2 s Reset timeout, and the helper
restarted it again; ready at 512.6 s, adapter powered.
- While testing, a `kill -9` with a pid taken from the container's `init.svc_debug_pid`
  property (the container's own pid namespace) hit another process on the host: the vendor's
  `vendor.qlm-service` (Qualcomm's license manager, a one-shot started at boot). Started again
  with `lxc-attach -n android -- /system/bin/start vendor.qlm-service`; running. Host pids come
  from `pgrep -f '^/vendor/bin/hw/...'`.
- Image with the extended helper: `ubuntu.img` `c0be5990...`, `userdata-ut.img` `eb878329...`
  (the helper in the image compared equal to the repository's); sent, checksum matched.

### Boot with `c0be5990...` (2026-11-26)

Bluetooth ready at 19.7 s (was about 70 s); the keyboard reconnected; no 60 s hang.
- 6.68 s: the GPIO error again (`unable to request gpio 318 (-16)`); the HAL failed and died at
  6.92 s. The helper: "the HAL failed to start the chip; waiting for it to restart", and
  restarted bluebinder at 13.87 s.
- Then three more restarts as "the kernel gave up on the HCI device", at 16.45, 17.40 and
  18.35 s, the last one refused by the limit ("already restarted bluebinder 3 times in a row");
  that start became ready at 19.68 s. The kernel logged only one Reset timeout in the whole
  boot (8.68 s, the first start), so those three were wrong: at boot a start that works took
  about 2 s from "Bluetooth binder initialized successfully" to ready (0.1 s in the live tests),
  and 0.5 s after the HAL came up the device was still down and not yet initializing.

Fix: after the HAL is up, the helper waits up to 4 s (`READY_WAIT_S`, longer than the kernel's
2 s) for bluebinder to become active, and only then looks at the device.

Live test (from `/run`): a warm start, no restart, active in 0.6 s; a cold start, one restart
4.5 s after the kernel's Reset timeout (114.7 s), active 7.4 s after the start; the HAL killed
during a cold start, restarted after the HAL came back (131.2 s), then once more after that
start's Reset timeout (133.3 s); active 14.1 s after the start. Every "kernel gave up" restart
matched a timeout in the kernel log.
- Image with it: `ubuntu.img` `3d95f8a9...`, `userdata-ut.img` `bc1e2811...` (helper compared
  equal); sent, checksum matched.

### Boot with `3d95f8a9...` (2026-11-26)

Bluetooth ready at 18.0 s; the keyboard reconnected; one restart, for a real failure:
- 6.75 s `unable to request gpio 318 (-16)`, 6.92 s the HAL failed; the helper restarted
  bluebinder at 13.91 s once the HAL had been restarted and stayed up.
- That start: HAL up at 15.94 s, ready at 17.98 s. The kernel's only Reset timeout (8.71 s)
  belongs to the failed first start. No other restart.

Item 2 status: adapter, toggle, flight mode, discoverable, pairing, earbuds (media) and keyboard
work, and the adapter comes up by itself at boot. Open: call audio over Bluetooth (item 3); the
Bluetooth address over days (stone's item 13: watch); upstream bluebinder (register the vhci
device after the HAL is up, or recreate it after a failed first power-on); why the btpower
driver powers the chip itself at boot (4.78 s) and holds its reset GPIO.

## 3. Audio

Goal: playback, recording and calls work on every route: speaker, earpiece, the phone's
microphones, USB earphones (a USB DAC), Bluetooth earphones (A2DP for media, HFP for calls);
the far end hears the uplink clearly.

What is seen (the maintainer, 2026-11-26, image `3d95f8a9...`):

| Route | Playback | Recording (outside calls) | Calls |
| --- | --- | --- | --- |
| Nothing plugged in | works | does not work | downlink works (earpiece and hands-free); uplink works but choppy, like stone before its fix |
| USB earphones (USB DAC) | works, a bit choppy, skips | works (earphone mic) | do not work at all (as with nothing plugged in) |
| Bluetooth earphones | works | does not work | no audio; the uplink is the phone's mic, choppy as above |

How audio works here (unlike stone, whose HAL could not be used): PulseAudio's droid modules
(`module-droid-card`, `module-droid-hidl`) load the vendor audio HAL (Qualcomm's AGM and PAL
layers, `libagm_pcm_plugin.so`) inside PulseAudio. The card is `droid_card.primary`, with
`sink.primary_output`. Calls: qcril's call audio requests reach the HAL through
`qcrilam-bridge.py` (item 1), and `lomiri-telephony-service-handler` switches the card to its
`voicecall` profile and picks the ports. USB DACs are separate ALSA cards (`module-udev-detect`).

### Recording: no microphone source (2026-11-26)

- `pactl list sources`: only `source.fake.sco` (a null source, the placeholder for Bluetooth
  SCO), which is the default source, and the sink's monitor. No droid source.
- PulseAudio at start: `Couldn't find compatible configuration for mix port "primary input"`,
  `Failed to open input stream.`
- `/vendor/etc/audio_policy_configuration.xml`: `primary input` and `fast input` offer only
  `AUDIO_FORMAT_PCM_8_24_BIT` (24 bits in 32-bit samples); every other mix port it could use is
  16-bit. The droid module cannot use that format. The Pixel 6a port had the same with its
  `AUDIO_FORMAT_PCM_FLOAT` outputs (no sink at all) and bind-mounts a 16-bit copy of the policy.
  Only PulseAudio reads this file here (`audioserver` does not run).
- Live test: the vendor file with `8_24` replaced by `16_BIT`, bind-mounted from `/run`,
  PulseAudio restarted. `source.primary_input` appeared (port `input-builtin_mic`) and became
  the default source. A 4 s `parecord` at 48 kHz: noise floor about -55 dBFS, sounds up to
  -14 dBFS, no window of exact silence. The call bridge reconnected both slots.

Fix: `usr/libexec/giuliac/audio-policy` with `giuliac-audio-policy.service` (after
`mount-android-partitions`, before `lxc-android-config`): writes the 16-bit copy of the
phone's own policy to `/run/giuliac/` at every boot and bind-mounts it over
`/android/vendor/etc/audio_policy_configuration.xml`. Based on the Pixel 6a port's.

### Call uplink choppy (2026-11-26)

What is seen (the maintainer): the far end hears the phone's microphone choppy in calls, the
same with nothing plugged in and with Bluetooth earphones; on Android the phone is used daily
and sounds normal.

Not stone's cause. Stone could not use the HAL and drove the DSP itself without ACDB (the
vendor's calibration database), so the uplink had no gain; here the HAL runs, with ACDB.
- A call's log (logcat of the HAL inside PulseAudio, captured live; the main buffer rotates in
  minutes): mode `IN_CALL`, the voice stream on `handset` and `handset-mic` (2 channels, 48 kHz,
  16 bit), echo cancellation on. `lomiri-telephony-service-handler`: profile `voicecall`, port
  `output-earpiece`, source not muted.
- Recorded 10 s of the call through the card's `voicecall-record` profile (HAL input source 4,
  `VOICE_CALL`: uplink and downlink mixed, 8 kHz): speech about -25 dBFS, peak -7 dBFS, and 167
  of 990 10 ms windows exactly zero, between words (the noise suppressor's silence). The
  maintainer listened: the recording is smooth. So the processed uplink on the phone was fine
  during a call the far end heard as choppy.
- ACDB, at every voice graph: "Unable to open file: /odm/etc/acdbdata/0x0", "Unable to read file
  size for offloaded parameter ... The data section will be zeroed out". In AudioReach's open
  source ACDB (`acdb_data_proc.c`, `GetOffloadedParameterData`), the path is the database's own
  relative file name added to the database directory: the vendor database itself names `0x0`.
  The same happens on Android. Two `.pmd` models it names are missing from the vendor partition,
  both for older NPU generations. Not the cause.
- `oplus_agm_common`: "can not open: /proc/audio_config/path" (ACDB sub path none). The vendor's
  `oplus_audio_extend` creates it only when the device tree has `oplus,config-path`, which the
  stock device tree does not. Same on Android.
- Then the next call (16:53, earpiece, speaker, earpiece again) was smooth, by the maintainer's
  test. Nothing on the call path was changed between the two calls. In between, PulseAudio was
  restarted once (to capture the HAL's start), as it had been before the choppy call too. IMS was
  registered over LTE (radiotech 16) the whole boot, so both calls used the modem's media path.
  Cause not known; possibly the network. To watch: if it comes back, note the time, Wi-Fi on or
  off, and where; `tools/phone-debug/call-capture.sh` (logcat of the HAL, and optionally a
  recording) can run again.

Found on the way: `vendor.ims_rtp_daemon` (Qualcomm's IMS media on the application processor,
used for video calls and media not handled by the modem) restarts about 12 times a minute all
boot long: "qvp_rtp_dpl_init_cb: Dpl initialize Failure", exit status 2. Not used by these LTE
voice calls. Open (item 1).

### USB earphones (2026-11-26)

The earphones (a USB DAC, "NICEHCK HiFi Audio") are ALSA card 1. PulseAudio's generic ALSA
module (`module-udev-detect`, `module-alsa-card`) drives them directly: playback and recording
work, and they become the default sink and source. Calls run in the DSP through the HAL, which
was never told that a USB headset is there: the droid card's `output-usb_headset` and
`input-usb_headset` ports stay "not available". `lomiri-telephony-service-handler` knows those
port names.
- The kernel has the vendor's USB audio offload (`snd_usb_audio_qmi`: the DSP drives the USB
  device itself); it registered the earphones (`uaudio_connect ... card_number:1`).
- Live (16:59): `connect=67108864;card=1;device=0` and `connect=2181038080;card=1;device=0`
  (Android's `AUDIO_DEVICE_OUT_USB_HEADSET` and `AUDIO_DEVICE_IN_USB_HEADSET`) sent to the HAL
  through PulseAudio's private D-Bus (`set_parameters`, as `qcrilam-bridge.py`), then port
  `output-usb_headset` and a 3 s tone at -30 dBFS: PAL opened `PAL_DEVICE_OUT_USB_HEADSET`
  (`usb-headphones`, 48 kHz, 16 bit) and started it, status 0.
- `pulseaudio-modules-droid` does this itself (`droid-extusbdev.c`: on a USB sound card it sends
  `connect=...;card=..;device=..` and makes the ports available), behind the option
  `usb_devices`, off by default. UBports' `module-droid-discover` adds the environment
  variable `PULSE_MODULES_DROID_EXTRA_CARD_ARGS` to the card's arguments.
- **The phone froze.** With `PULSE_MODULES_DROID_EXTRA_CARD_ARGS=usb_devices=true` (drop-in in
  `/run`) and PulseAudio restarted at 17:03:03: the DSP started a USB offload stream at
  17:03:03.90 (`handle_uaudio_stream_req: card#:1 dev#:0 ... en:1`, ret 0); the journal ends at
  17:03:04.45, no panic, no error. Black screen, no response to the power key; the maintainer
  held the power key to restart it. The likely cause: at start PulseAudio's ALSA module also
  opens the same USB card to probe it, so the host's USB audio driver and the DSP's offload used
  the device at the same time. The 16:59 test did the same offload with the ALSA sink idle and
  did not freeze. On Android nothing on the host opens a USB card the DSP uses.
- The test files on the phone were removed; the drop-in was in `/run` and is gone.

Fix (2026-11-26): USB audio through the HAL's USB offload, as on Android.
`usr/lib/systemd/user/pulseaudio.service.d/zz-giuliac-usb-audio.conf`:
- `PULSE_MODULES_DROID_EXTRA_CARD_ARGS=usb_devices=true`: the droid card's own USB detection;
- `PULSE_SCRIPT=%t/giuliac-touch.pa`, made by `ExecStartPre` from UBports' `touch.pa` with the
  `load-module module-udev-detect` line removed (at every start, so it follows the installed
  file). On this phone `module-udev-detect` handles only USB sound cards: the phone's own card is
  not an ALSA card in PulseAudio. Without it nothing on the host opens a USB card the DSP uses.

Why it also fixes playback: through the host's ALSA module, the maintainer heard a skip every
few seconds and a pop in either ear every few seconds with the screen on, none with the screen
off. PulseAudio's debug log (60 s of music): 393 "Found underrun" on the USB sink, in bursts
when the screen was touched (with Qt UI sound streams on the same sink, at media-hub's 90 ms
latency), and nothing at all between them, where the pops were: so the pops happen below
PulseAudio, in the host USB driver's transfers (`snd_usb_audio` is built in, `lowlatency=Y`).
With the screen on the display driver also checks the panel every 5.1 s
(`dsi_display_check_status`). The DSP times its own USB stream, as it does the speaker and
earpiece.

Live test (drop-in and the 16-bit policy from `/run`; PulseAudio restarted, earphones in): no
freeze; only `droid_card.primary`; `output-usb_headset` and `input-usb_headset` available and
active; default sink and source on them. The maintainer: (1) music without pops or skips, screen
on or off, keyboard clicks mixed in; (2) a voice recording uses the earphone mic; (3) a call is
clear both ways in the earphones, switching to hands-free and back works; (4) unplugged, it
switches to the speaker by itself, and plugged back in works. The final drop-in, tested the same
way: the generated script differs from `touch.pa` only in that line.

Image with `giuliac-audio-policy` and `zz-giuliac-usb-audio.conf`: `ubuntu.img` `d41f0821...`,
`userdata-ut.img` `d7a50eb9...`; sent over Wi-Fi, checksum matched. To check after its reboot:
`source.primary_input` exists (the policy's bind mount is in place), no `module-udev-detect`,
the earphones show up as `output-usb_headset` when plugged in.
- After the reboot (2026-11-26): `giuliac-audio-policy` active, the policy bind-mounted (no
  `8_24` left), `source.primary_input` present; PulseAudio on `%t/giuliac-touch.pa` (only the
  `module-udev-detect` line differs), `usb_devices=true`, only `droid_card.primary`. The
  maintainer plugged the earphones in, out and in again (`uaudio_connect` at 17:39:46,
  `uaudio_disconnect` at 17:40:01, `uaudio_connect` at 17:40:35): both ports available and
  active, default sink and source on them; no freeze.

### Bluetooth calls (2026-11-26)

What is seen: with Bluetooth earbuds, calls have no audio, and the uplink is the phone's own
mic. `lomiri-telephony-service-handler` switches the earbuds to `handsfree_head_unit` and the
droid sink to port `output-bluetooth_sco`; PulseAudio: `Failed to create output audio patch
"primary output"->"BT SCO" (22)`.

Reproduced without a call (earbuds to `handsfree_head_unit`, then the sink's port), with the
HAL's log. The droid module sends `BT_SCO=on` before the route (`stream_update_bt_sco`), and:
- PAL: "SCO output and input devices are all unavailable": nothing told the HAL a SCO device
  is connected (on Android the audio policy sends `connect=` for it);
- AHAL: "Cannot route stream to SCO if A2dp is not suspended" (Android's Bluetooth stack sends
  `A2dpSuspended=true` before a SCO link).

With `connect=16` (`AUDIO_DEVICE_OUT_BLUETOOTH_SCO`), `connect=2147483656`
(`AUDIO_DEVICE_IN_BLUETOOTH_SCO_HEADSET`) and `A2dpSuspended=true` (through PulseAudio's
private D-Bus) the route was made: `PAL_DEVICE_OUT_BLUETOOTH_SCO` (`bt-sco`, back end
`SLIM-DEV1-RX-7`) started, and the kernel's SLIMbus driver opened the channel to the chip
(`btfm_slim_enable_ch: port: 16`). But a tone played to it was not heard, at 16 kHz or at
8 kHz (`bt_wbs=off`).

Why: the SCO link's data path. Linux 6.1 (`hci_setup_sync()`) uses Enhanced Setup
Synchronous Connection whenever the controller has it (`commands[29] & 0x08`) and the driver
does not set `HCI_QUIRK_BROKEN_ENHANCED_SETUP_SYNC_CONN`. Enhanced Setup names the data path,
and a SCO socket's is HCI (`sco.c`: `codec.data_path = 0x00`) unless userspace sets `BT_CODEC`,
which ofono does not. So the call audio was carried over HCI to the host, where nobody reads it
(UBports' PulseAudio runs Bluetooth calls as "SCO over PCM"), and the DSP's audio arrived at a
chip interface the link did not use. Stone's 5.4 kernel always used the legacy command, which
leaves the link on the controller's default path (stone `roadmap-hardware-2.md`, "Wideband
Bluetooth calls").

Fix, part 1: `kernel/vhci/0001-Bluetooth-hci_vhci-legacy-SCO-setup-option.patch`: a module
parameter of `hci_vhci`, `legacy_sco` (default on), that sets that quirk on the vhci device.
The stock `bluetooth.ko` is unchanged. `tools/build-rootfs.sh` builds `hci_vhci.ko` from the
stock source with the patch, as an external module against `out/kernel` (an edited kernel tree
would build a `-dirty` release, and the running kernel would refuse the module). Vermagic
unchanged; the 54 imported symbol checksums match. Narrowband only: the legacy command cannot
carry mSBC from the DSP's linear PCM, and UBports' `touch.pa` already has `enable_msbc=false`.

Live test (module swapped by `rmmod`/`insmod`, Bluetooth restarted): the earbuds did not
reconnect by themselves after the restart (`bluetoothctl connect` did; stone needed an
auto-reconnect service). `btmon`: "Setup Synchronous Connection" (legacy), "Synchronous Connect
Complete", air mode CVSD, no SCO data over HCI. A 3 s tone at 8 kHz: heard, clean.

Fix, part 2: `usr/libexec/giuliac/bt-sco-hal.py` with the user unit `giuliac-bt-sco-hal.service`
(`PartOf` and wanted by `pulseaudio.service`): it follows PulseAudio's cards (`pactl
subscribe`). While a bluez card offers a hands-free profile, the HAL has `bt_wbs=off`,
`connect` for the SCO output and input, and `A2dpSuspended=true`; when none does, the reverse.
A2DP suspension only stops the HAL's own A2DP offload, which is not used (media goes through
BlueZ and PulseAudio), so it is set as long as a headset is connected, ahead of any call.

Live test: the maintainer's calls with the earbuds: clear both ways (earbud mic); the volume
keys change the call volume (the HAL got `SetVoiceVolume`; the on-screen display says
"Speakers", as on stone).

Image with both parts: `ubuntu.img` `505de4fc...`, `userdata-ut.img` `45f5e931...` (the
module in the image has the running kernel's vermagic and `legacy_sco`); sent over Wi-Fi,
checksum matched. To check after its reboot: `legacy_sco` is `Y`, `giuliac-bt-sco-hal` runs and
logs the earbuds when they connect, a call with the earbuds has audio both ways.

### adb lost after the USB earphones (2026-11-26, image `d41f0821...`)

The maintainer: adb gone after using the USB earphones. Not the audio fixes: the open USB
cable detection issue of item 1, hit a new way.
- 17:39:42 the earphones went in: usb-moded left device mode, adbd stopped (correct).
- The cable came back later; the gadget was `configured` (the computer enumerated it) and the
  `usb` supply read `online=1`, but the only event usb-moded evaluated was `online=0` (18:13:43)
  from OnePlus's `mms_wired` "usb" supply; mode stayed `undefined`, adbd stopped.
- Recovered with `udevadm trigger --action=change /sys/class/power_supply/usb`: usb-moded
  evaluated it again, `charging_only -> rndis_adb`, adbd active, adb back.
- With USB audio in use this will recur; the fix (item 1) is still to give usb-moded a source
  of cable events it can rely on.

### After the reboot into `505de4fc...` (2026-11-26)

- `legacy_sco` is `Y`; `giuliac-bt-sco-hal` connected the SCO devices when the earbuds came
  (18:20:23).
- The maintainer's first call with the earbuds after the reboot (18:21:37): every sound in it
  (both voices, the ringtone, the hang-up tone) "like talking with a hand over the mouth".
  Routing was as before (`output-bluetooth_sco`, `input-bluetooth_sco_headset`). The HAL's log
  of that call had already rotated out of logcat (main buffer: about two minutes).
- Then a test without a call reset the HAL's SCO state in the helper's order (disconnect,
  `bt_wbs=off`, connect, `A2dpSuspended=true`) and started a near-silent stream: the SCO device
  at 8000 Hz (`SLIM-DEV1-RX-7 rate ... 8000`), so `connect` does not reset the rate. The next
  calls were normal. What made the first one muffled is not known; to catch it, the HAL's log
  should be captured from boot through the first call after a reboot.
- Also seen: music, an incoming call (normal), the far end hangs up, then the music plays in
  the right earbud only; the next call is in both; some time later the music is stereo again.
  PulseAudio's side is symmetric: `bluez_sink...a2dp_sink` 2 channels front-left/front-right,
  100% both, balance 0; media-hub's stream equal on both channels; codec `sbc_xq_552` (SBC with
  the channels coded separately). Probably the earbuds: one bud receives A2DP and relays it to
  the other, which rejoins late after the link goes from HFP back to A2DP. To check: the same on
  Android, and with plain SBC.

### Calls with only the ringback tone: the call handler crashed (2026-11-26)

What is seen (the maintainer): Bluetooth calls with only the ringback tone, then no audio.
- HCI trace of such a call (`btmon`): no Setup Synchronous Connection at all, so no SCO link.
- `lomiri-telephony-service-handler` (0.6.2) logged nothing for the call ("Setting up
  pulseaudio for voice call" missing). It had crashed at the end of the call before, at
  18:27:27, while restoring the earbuds to A2DP: "Restoring PulseAudio default source to ...",
  then `Assertion '*_head == _item' failed at ../src/pulse/mainloop.c:530, function
  cleanup_time_events(). Aborting.` (`status=6/ABRT`). D-Bus started a new one 0.7 s later.
- The new handler was registered with Telepathy and saw the calls (it logged the ringback),
  but its `HandledChannels` held `Call1Channel9`, the call that had just ended, whose object no
  longer existed ("No such object path" at start). Its call audio starts when the number of calls
  goes from 0 to 1, which this dead entry prevented. (Item 1: "a restarted handler doesn't set
  the PulseAudio voicecall profile": the same effect.)
- `systemctl --user restart lomiri-telephony-service-handler` with no call active:
  `HandledChannels` empty (`ao 0`).
- The crash: `handler/qpulseaudioengine.cpp` (UBports `lomiri-telephony-service`, main) runs a
  `pa_threaded_mainloop`; the restore (`restoreVoiceCall()`) sets the card profile, default sink
  and default source, each waited for in `handleOperation()`, which on a cancelled operation
  tears the context down (`releasePulseContext()`) in the middle of that sequence. No obvious
  double free in the file; no core dump (`coredumpctl` and `gdb` are not installed, core files
  are not kept). Once in three days of logs. For upstream, with a backtrace if it comes again.
- The clean restart did not bring calls back either: the next call reached the approver, the
  indicator, the dialer and the shell (`CallEntry::onCallStateChanged`), not the handler, which
  logged only ofono's ringback. Mission Control, which hands call channels to the handler, no
  longer dispatched to it. `systemctl --user restart telepathy-mission-control-5`, then the
  handler: both accounts reconnected (new connection names), the handler started without the
  "No such object path" warnings, and the maintainer's call had audio both ways (the ringback
  tone also at its normal volume again; it had been very loud).

Fix: `usr/lib/systemd/user/lomiri-telephony-service-handler.service.d/zz-giuliac-recover.conf`:
`After=telepathy-mission-control-5.service`, and an `ExecStopPost` that restarts Mission
Control (`--no-block`) when the handler's `SERVICE_RESULT` is not `success`; a normal stop or
restart does nothing more. Live test (drop-in in `/run`): `kill -ABRT` of the handler at
18:49:37.17; "handler ended with signal (killed ABRT): restarting Mission Control"; Mission
Control back at 18:49:37.33, and it activated a new handler itself (18:49:37.51). The
maintainer: a Bluetooth call after that has audio both ways, and a call interrupting music works.

Image with the drop-in (and everything above): `ubuntu.img` `998c19b1...`, `userdata-ut.img`
`9e9affc5...`; sent over Wi-Fi, checksum matched.

### First Bluetooth connection after boot, earbuds at boot, Wi-Fi (2026-11-26, image `998c19b1...`)

The maintainer, after installing and rebooting: the first connection of the earbuds after a
boot always gives muffled call audio ("extremely unclear and somehow louder"), a disconnect and
reconnect makes it normal; the earbuds do not connect by themselves at boot (connected in
Settings); and Wi-Fi was lost.

The journal of this boot starts at 36 s (the first 36 s were not kept; earlier boots had
entries from about 2.6 s). Not looked into yet.

**Muffled first connection.** ofono's negotiation was the same on both connections
(`+BRSF: 2017`, `AT+BAC=1,2`, `+BCS: 1` for CVSD). Reproduced on a fresh HAL (PulseAudio
restarted, which also disconnects the earbuds, then the earbuds connected in Settings), with the
HAL's log:
- `bt-sco-hal.py` sent `bt_wbs=off` before `connect`; a fresh HAL drops it (no SCO device yet),
  and `connect` set the device to `BT SCO device samplerate 16000`: 16 kHz over an 8 kHz CVSD
  link. Earlier tests had worked because the HAL had already been set to 8 kHz while connected.
- At PulseAudio start the helper sent `disconnect` with nothing connected, and the HAL's counts
  went to `scoOutConnectCount=-1, scoInConnectCount=-1`; the real connect then only brought
  them to 0, so the devices stayed unavailable.

Fix in `bt-sco-hal.py`: `connect` first, then `bt_wbs=off` and `A2dpSuspended=true`; a
`disconnect` only after a connect it sent (it starts as "not connected"). Live (fresh HAL, the
earbuds connected): counts 1 and 1, the device at 8000 Hz; the maintainer's call clear both
ways.

**Earbuds at boot.** BlueZ does not connect anything when the adapter powers on (stone
`roadmap-release.md` item 13). `usr/libexec/giuliac/bt-autoconnect.py` with
`giuliac-bt-autoconnect.service` (wanted by `bluetooth.service`): stone's service, with its state
in `/var/lib/bluetooth/giuliac-bt-autoconnect.json` (a persistent writable path; bluetoothd
only reads the adapter-address directories there). On power on, or when the adapter appears
powered (boot, bluebinder restarts), it connects the paired, trusted audio devices that were
connected, or else the last one used; 3 attempts, 10 s apart; not the ones the user
disconnected. Live: Bluetooth off and on through BlueZ, the earbuds reconnected 2 s later
("powered on; reconnecting: Moondrop Nekocake", "connected").

**Wi-Fi.** The interface was `wlp1s0` this boot, `wlan0` before. NetworkManager's connection
("Not 6GHz") is bound to `wlan0`, so it did not apply; the maintainer's reconnect in Settings
made a second one ("Not 6GHz 1"), bound to `wlp1s0`. `udevadm`: `ID_NET_LINK_FILE` is
systemd's `99-default.link` (`NamePolicy` ending in `path`), `name_assign_type` 4 (renamed). A
renamed interface must be down: when the Android side brings `wlan0` up before udev gets to it,
the rename fails and it stays `wlan0` (most boots); this boot udev was first.
Fix: `usr/lib/systemd/network/10-giuliac-wlan0.link`: match `Path=platform-1c00000.qcom,pcie-
pci-0000:01:00.0`, `Type=wlan`, `OriginalName=wlan*`; `NamePolicy=` (empty), `Name=wlan0`,
`MACAddressPolicy=none` (as before). `udevadm test-builtin net_setup_link` with the file: it
applies, "using specified Name=wlan0" (tested without `OriginalName`, which cannot match an
already renamed interface). After the reboot, "Not 6GHz" applies again; "Not 6GHz 1" is unused.

Image with the three fixes: `ubuntu.img` `03d4abf0...`, `userdata-ut.img` `ed92060f...`
(the link file, `bt-autoconnect.py` with its unit, and the changed `bt-sco-hal.py` checked in the
image); sent over USB, checksum matched. To check after its reboot: the interface is `wlan0` and
"Not 6GHz" active; the earbuds connect by themselves; the first call after the boot is clear.

### After the reboot into `03d4abf0...` (2026-11-26)

The maintainer: all three fixed (Wi-Fi on "Not 6GHz", the earbuds connect by themselves, the
first call after the boot is clear). The boot log:
- `wlan0` connected, "Not 6GHz". A second interface `wlp1s0`, down, MAC with the locally
  administered bit: the driver's Wi-Fi Aware interface, `cnss_pci 0000:01:00.0 wlp1s0: renamed
  from wifi-aware0` (99-default.link). The link file now matches the device (`Path`,
  `Type=wlan`) with an empty `NamePolicy` and no `Name`, so udev renames none of its interfaces:
  `udevadm test-builtin net_setup_link` on both: "not renaming".
- The journal again starts at 35.7 s, so the autoconnect and SCO helper logs of the boot are
  missing. Cause: until the network time (about 35 s) the clock is the raw RTC, 2026-10-15
  11:58, so the start of every boot is logged six weeks in the past. The journal is at its limit
  (498 MB of `SystemMaxUse=500M`; development images also take kernel messages), and journald
  deletes the files it sees as oldest first: those of the early boot. Archived files dated
  10-15 11:58 are still among the November ones. Earlier boots kept their start because the
  journal was not yet full.
- Fix: `tools/build-rootfs.sh` puts an empty `/usr/lib/clock-epoch` in the image, stamped with
  the build time; systemd 255 (PID 1) moves the clock forward to its mtime at boot when the clock
  is earlier, so the early boot is logged close to the real time.

Image with both: `ubuntu.img` `b6b48960...`, `userdata-ut.img` `e12765c1...` (`clock-epoch`
in the image with mtime 2026-11-26 19:17:56, the link file compared equal); sent over USB,
checksum matched. To check after its reboot: the journal starts at the beginning of the boot,
dated at or after the build time; `wifi-aware0` keeps its name.

### After the reboot into `b6b48960...` (2026-11-26)

- `wlan0` (connected, "Not 6GHz") and `wifi-aware0` (down) keep their kernel names.
- The journal now starts at 2.69 s ("Journal started"), dated 19:17:56 (the clock-epoch); the
  network time came at 35.6 s (19:22:36). But 5.3 to 35 s was still missing, and with it
  bluebinder, the retry helper, the autoconnect and SCO helper logs (all of them active and
  working).
  - journald at the flush (2.79 s): "System Journal ... is 497.1M, max 500.0M, 2.8M free",
    "Realtime clock jumped backwards relative to last journal entry", "Rotating system
    journal" (the epoch time is earlier than the end of the previous boot, about 19:22).
  - The first archive of this boot holds 2.69 to 5.32 s: the boot (kernel and Android messages,
    `ReadKMsg=yes` on development images) filled an 8 MB file in 2.6 s. The file with 5.3 to
    35 s was rotated as well and is gone: at the size limit every rotation deletes archived
    files, and it went among them. (`/run/log/journal` is empty; the Oct 15 file that remained
    after the last boot was deleted at this one.)
- Fix (development images): `overlay-devel/.../journald.conf.d/zz-giuliac-bringup.conf` also
  sets `SystemMaxUse=2G` and `SystemMaxFileSize=128M`, so a whole boot fits in one file and the
  journal is far from its limit. Applied live (a copy as `/run/.../zzz-giuliac-test.conf`, since
  the same name in `/etc` takes precedence): "max 2.0G, 1.5G free". To check at the next boot.

### adb after the USB earphones: usb-moded and a late "online" (2026-11-26)

Sequence (the maintainer): cable out, earphones in, earphones out, cable in: adb did not come
back, and developer mode was gone from Settings (enabling it did not help). A `udevadm
monitor` recording caught the unplug only (it ended there): role switch change, PD supply
(`ucsi-source`) change, Type-C partner removed, `usb` supply `online=0`.
- usb-moded's log at the plug-in (19:32:24): a change event from the `usb` supply (`oplus_mms/
  wired/usb`), "evaluate online=0", then the PD supply's event, which usb-moded does not
  evaluate. Afterwards the `usb` supply read `online=1`, the Type-C partner was back and the
  gadget `configured`, but usb-moded stayed "undefined". OnePlus's driver sends the event before
  it sets `online=1`, and none after. `udevadm trigger --action=change` on the supply makes
  usb-moded read it again (`charging_only -> rndis_adb`).
- This is the same failure as item 1's "USB mode lost" at full charge.

Fix: `usr/libexec/giuliac/usb-recheck.py` with `giuliac-usb-recheck.service` (multi-user, after
usb-moded): it follows `udevadm monitor` for the Type-C, USB role and PD supply events (not the
`usb` supply, so its own trigger cannot set it off), and after each one checks at 1, 3, 6 and
10 s: if the `usb` supply reads online and `usb_moded_util -q` says "undefined", it replays the
supply's change event.

Live test (transient unit), the same sequence: the plug-in at 19:37:26 gave usb-moded only
"evaluate online=0"; at 19:37:30.99 "cable present (usb online=1) but usb-moded is in
undefined: replaying the supply's change event"; usb-moded "evaluate online=1 type=USB",
`disconnected -> pc_connected`, `rndis_adb`; adb back by itself (the maintainer).

Image with `usb-recheck.py` and the development journal limits (2 GB, 128 MB files):
`ubuntu.img` `db482a49...`, `userdata-ut.img` `35f2d5de...`. The copy over USB networking failed
(10.15.19.82 timed out): toggling developer mode in Settings had saved `rndis_adb`, so the phone
was on NetworkManager's shared address 10.42.0.1 instead of `giuliac_dev`'s (`usb-dev-mode`
selects it again at the next session start). Sent over Wi-Fi; checksum matched.

### adb after the USB earphones, part 2: a stale rndis0 (2026-11-26, image `db482a49...`)

After the reboot the maintainer repeated the sequence; adb came back and was lost again 3 s
later. usb-moded's log: the watcher's replay worked (102 s, `giuliac_dev` selected), then
"mode giuliac_dev: network interface rndis0 does not exist", three 1 s retries, "mode setting
failed, try charging_only". Asking for the mode again (`usb_moded_util -s giuliac_dev`) failed
the same way.
- `rndis0` was still registered (`ip -d link`: ifindex 15, `parentbus gadget parentdev
  gadget.0`), but `/sys/class/net/rndis0` was a dangling link: in host mode the controller
  removes its gadget device and makes a new `gadget.0`, without the interface. usb-moded checks
  the sysfs path. (`rndis_adb` worked after the first fix because NetworkManager's tethering sets
  up its network, not usb-moded.)
- Removing `/sys/kernel/config/usb_gadget/g1/functions/rndis.usb0` (not linked in
  `charging_only`) removed the interface; `usb_moded_util -s giuliac_dev` then remade the
  function with a new `rndis0`: `giuliac_dev` active, adb back.

Fix, in `usb-recheck.py`: at each check (1 to 15 s after a Type-C event), if `rndis0` is
dangling and no configuration links the function, it removes the function; if usb-moded is in
`charging_only` with a cable present and a different saved mode (`get_config`, not
`charging_only` or `ask`), it asks for the saved mode once. Chargers have their own mode in
usb-moded. Live test (transient unit), the same sequence: 2113 s "rndis0 was left on a removed
gadget device: removed the RNDIS function", 2128 s the replay, `giuliac_dev`; adb back by itself
(the maintainer).

### IMS media daemon restart loop (item 1, 2026-11-26)

`vendor.ims_rtp_daemon` (Qualcomm's IMS media on the application processor: Wi-Fi calling and
video calls; VoLTE voice runs in the modem) restarted about every 5 s all boot long. Its log
(logcat, one run):
- QMI service registered, AIDL `vendor.qti.ImsRtpService.IRTPService` registered;
- `qpNetSetReadFds - DataD IPC socket not available`, `qpCheckSockEventsOnNetConnProfiles :
  pNetConnProfileArray NULL`, `qpDplMainLoop : DPL Initialize Failed, Exit`,
  `SingoConfig::Init()| FATAL error cannot recover: Unable to get DPLConfig`, then
  `qvp_rtp_dpl_init_cb: Dpl initialize Failure`; exit status 2.
- The messages are in `lib-imsdpl.so` (its IPC to the data daemon). `vendor.ims-dataservice-
  daemon` runs and `vendor.ims.DATA_DAEMON_STATUS` is 1; `imsdaemon` (with its `ims_datad`
  socket) accepts the RTP daemon as a client and releases its PDN reference when it exits. What
  is missing is the DPL configuration and network connection profiles, which on Android come
  from the framework's IMS service (not on Halium). ofono does not use Wi-Fi calling or video
  calls here, so there is nothing to bring it up for.

Fix: `usr/share/halium-overlay/vendor/etc/init/ims_rtp_daemon.rc` (bind-mounted over the
vendor's by the Halium overlay): the same service, `disabled`, and without the vendor's
`restart` on `vendor.ims.DATA_DAEMON_STATUS=1`. Live: `stop vendor.ims_rtp_daemon` in the
container; no restart in the next seconds; ofono IMS `Registered` and `VoiceCapable` true.

Image with this and the extended `usb-recheck.py`: `ubuntu.img` `be670c24...`,
`userdata-ut.img` `0355dbde...` (the `.rc` mode 0644, the watcher compared equal); sent over
Wi-Fi, checksum matched. To check after its reboot: `init.svc.vendor.ims_rtp_daemon` stopped
and no restarts; IMS registered; a call and an SMS work; the journal keeps the whole boot.

### After the reboot into `be670c24...` (2026-11-26)

The maintainer: VoLTE and MMS still work. The boot log:
- `ims_rtp_daemon`: the only line is init parsing the overlay's `.rc` (3.22 s); no start,
  `init.svc.vendor.ims_rtp_daemon` unset, `sys.init.updatable_crashing` gone. IMS registered.
- The journal is continuous from 0 s (entries in every 10 s from 0 to 70 s): the 2 GB limit and
  128 MB files keep the whole boot.
- `giuliac-usb-recheck` and `giuliac-bt-autoconnect` active; the autoconnect tried the earbuds
  three times (`br-connection-page-timeout`: not around) and left them to connect by themselves.

## 4. Haptics

Goal: vibration for notifications, calls and alarms, and touch feedback (keyboard) about as
strong as on Android.

What is seen (stage 2, 2026-11-26): no vibration at all.

How it works: `hfd-service` (UBports, 0.2.3) gives vibration to the session over D-Bus
(`com.lomiri.hfd.Vibrator`). Its backends, by `HFD_VIBRATOR_IMPL`: `binder` (`binder-aidl`,
`binder-hidl`), `hybris`, `leds`, `legacy`, `sysfs`, and force feedback on an input device.

On the phone:
- The motor is a linear resonant actuator (LRA) on the PMIC's haptics block: `qcom-hv-haptics`
  on pm8550b (`qcom,vibrator-type = 809`, predefined effects with patterns and brake). Loaded too,
  without hardware of theirs here: `oplus_haptic`, `si_haptic`, the Awinic `aw_haptic` driver
  (`/dev/awinic_haptic`).
- The only force feedback input device is `qcom-hv-haptics` (event4). hfd-service logged
  "rumbling with magnitude: 24576 for 10ms" for every touch, but nothing moved: an `FF_RUMBLE`
  upload to event4 returns `EINVAL` (tested), and an `FF_CONSTANT` effect plays. hfd-service had
  chosen force feedback at boot.
- The vendor's vibrator HAL runs (`vendor.qti.hardware.vibrator.service`,
  `android.hardware.vibrator.IVibrator/default`: capabilities `0x2f`, effects CLICK, DOUBLE_CLICK,
  TICK, THUD, POP, HEAVY_CLICK).

Step 1: `HFD_VIBRATOR_IMPL=binder-aidl` (drop-in in `/run`, hfd restarted): "Using binder AIDL
vibrator"; the maintainer: the keyboard vibrates now, but weaker than Android's. hfd-service's
AIDL backend (`vibrator-binder-aidl.cpp`) only calls `on(durationMs)` and `off()` (no amplitude,
no effects), so a key is a 10 ms `on()`, which the motor barely starts in. Android's keyboard
plays the HAL's predefined effects (`perform`).

Comparison through the HAL directly (python3-gbinder; a null callback object crashes the Python
binding, so a real one, VINTF stability): `on(10)`, `perform(TICK, MEDIUM)`, `perform(CLICK,
MEDIUM)`, `perform(CLICK, STRONG)` (each 9 ms). The maintainer: `on(10)` the weakest, TICK medium
the closest; with the keyboard, TICK medium still a bit weak, CLICK strong close to Android.

Fix:
- `tools/hfd-feedback/hfd-feedback.c`, built by `tools/build-rootfs.sh` into
  `/usr/lib/giuliac/libgiuliac-hfd-feedback.so` (clang for aarch64 glibc, no sysroot: it
  declares the few functions it uses). Loaded into hfd-service with `LD_PRELOAD`, it wraps
  `gbinder_local_request_append_int32` (remembers the last value) and
  `gbinder_client_transact_sync_reply`: an `on` (transaction 3) to
  `android.hardware.vibrator.IVibrator` of at most 20 ms becomes `perform(CLICK, STRONG, null)`
  (transaction 4). `GIULIAC_HFD_SHORT_MAX_MS`, `_EFFECT` and `_STRENGTH` change that. Longer
  vibrations are unchanged.
- `usr/lib/systemd/system/hfd-service.service.d/zz-giuliac-haptics.conf`:
  `HFD_VIBRATOR_IMPL=binder-aidl`, the `LD_PRELOAD`, and an `ExecStartPre` that waits up to 30 s
  for `init.svc.vendor.qti.vibrator` to be `running` (after `lxc-android-config`).

Live: the HAL logged "Vibrator perform effect 2" for each key with TICK, and the driver played
"custom data 0 ... magnitude=0x7fff" with CLICK strong; notifications still vibrate (the
maintainer). The keyboard with CLICK strong feels close to Android (the maintainer).

Image with both: `ubuntu.img` `723f6ebf...`, `userdata-ut.img` `a1f86ad6...` (library and
drop-in in the image); sent over Wi-Fi, checksum matched. To check after its reboot: hfd-service
"Using binder AIDL vibrator" with the library loaded; keyboard and notifications vibrate.

### After the reboot into `723f6ebf...` (2026-11-26)

The maintainer: haptics still work. hfd-service runs with the library loaded (it is in its
memory map). But the journal had no hfd-service lines, and lost 10 to 30 s of the boot again;
hfd-service's start time read 1970-01-01 17:36:50 (EST) although it started at 7.66 s.

The clock this boot:
- 0.75 s, kernel: `rtc-pm8xxx ... setting system clock to 1970-01-01T22:36:44 UTC`: the PMIC's
  RTC does not hold the time (Qualcomm keeps it as an offset elsewhere).
- 2.7 s: the clock-epoch, 2026-11-26 20:58:37.
- 5.44 s: `timekeeper restore` (`/data/time/timekeep`, written at the last shutdown): the right
  time, 21:02:57.
- About 7 s: back to 1970. Qualcomm's `time_daemon` (Android init, `init.time_daemon.rc`,
  `capabilities SYS_TIME`): logcat "starting service 'time_daemon'" at 02:02:58 UTC, its next
  lines dated `01-01 22:36:50`. It sets the system clock to the RTC plus its saved offset; its
  files (`/data/vendor/time/ats_*`) are dated 1970: on Android the framework keeps them current.
  At 22:36:54 it took the modem's network time (`genoff_opr: ... val = 1795744983000`) for its
  own offsets only. The clock stayed in 1970 until systemd-timesyncd at about 35 s.
- So the entries of 7 to 35 s were dated 1970, and journald deleted them first as the oldest
  (the same as the Oct 15 dates before the clock-epoch). Earlier boots: the same, with an older
  offset (Oct 15) in place of 0.

Fix: `usr/share/halium-overlay/vendor/etc/init/init.time_daemon.rc`: the same trigger and
service without `capabilities SYS_TIME`, so time_daemon runs for its other users (the modem's
time services) but cannot set the clock; timekeeper and systemd-timesyncd keep it, as on other
Ubuntu Touch ports. Not tested live (it acts only at its start, and a restart would set the
clock to 1970 again); to check at the next boot.

Image with it: `ubuntu.img` `fffc823b...`, `userdata-ut.img` `70db9180...` (the `.rc` in the
image has no `capabilities` line); sent over Wi-Fi, checksum matched. To check after its reboot:
no unit start time in 1970, the journal without a gap, `time_daemon` running.

### After the reboot into `fffc823b...` (2026-11-26)

- Unit start times all on 2026-11-26: `lxc-android-config` 21:06:15 (the clock-epoch time),
  `timekeeper` 21:06:17, then the restored time: `systemd-timesyncd` 21:11:26, `hfd-service`
  21:11:27, `bluebinder` 21:11:35. The network time at 36.3 s (21:11:57) moved the clock only a
  little. No 1970 times.
- The journal is continuous (entries in every 10 s from 0 to 60 s), and hfd-service's start is in
  it: "Starting vibrator impl", "Using binder AIDL vibrator", "Using sysfs leds".
- `time_daemon` runs (pid 3903), without `SYS_TIME`.

Item 4 status: vibration and keyboard feedback work through the vendor's HAL, at boot by
themselves.

## 5. Sensors

Goal: rotation, proximity in calls, automatic brightness, and readings from the other sensors
(compass, gyroscope); GNSS (satellite positioning) after them.

What is seen (stage 2, 2026-11-26): rotation and proximity work (the maintainer). The light
sensor and automatic brightness do not; the others untested.

How it works: `sensorfwd` (the sensor framework daemon) reads the vendor's sensors HAL through
its hidl adaptor and serves the sensors on D-Bus; Lomiri (rotation) and `repowerd` (screen power:
proximity, brightness) are its clients. repowerd reads
`/usr/share/repowerd/device-configs/config-default.xml`, then `config-<deviceinfo Name>.xml`
(`giuliac`). The default has `config_automatic_brightness_available` false and no lux to
brightness curve.

On the phone:
- sensorfwd lists, from the HAL: accelerometer and gyroscope (`icm456xx`), magnetometer
  (`mmc56x3x`), light and proximity (`tcs3720 Oplus`), plus fused sensors.
- Readings through QtSensors (stone's `sensors-monitor.qml`), phone standing: orientation `1`,
  accelerometer `0.01, 8.54, 4.76` m/s², light 174 to 400 lux, proximity `near=false`, gyroscope
  about 0, magnetometer `21, -50, -32` µT (about 63 µT in total, the size of the Earth's field).
  So the light sensor works; only repowerd's config was missing, as on stone.
- repowerd started at 5.9 s and sensorfwd was ready at 10.1 s; repowerd got the sensors only
  because it happened to wait for sensorfw on D-Bus (on stone the same race left it with null
  sensors).
- The vendor's curve is in `/odm/overlay/OPlusFrameworksResTarget.apk`, the only one of the
  framework overlays that sets it: `config_automatic_brightness_available` true, 35
  `config_autoBrightnessLevels` (1 to 40000 lux), 36 `config_autoBrightnessDisplayValuesNits`
  (6 to 800 nits), `config_screenBrightnessNits [2, 800]` to
  `config_screenBrightnessBacklight [1, 255]`, `config_screenBrightnessDim` 16. The panel is
  `/sys/class/backlight/panel0-backlight` (`max_brightness` 4094); repowerd scales value/255
  onto it.

Fix:
- `tools/repowerd-config-from-overlay.py` (stone's generator; names and comments changed) makes
  `usr/share/repowerd/device-configs/config-giuliac.xml` from that overlay: automatic brightness
  available, the 35 levels, the nits converted to 2..255 through the vendor's linear nits to
  backlight mapping, dim 16.
- `usr/lib/systemd/system/repowerd.service.d/zz-giuliac-sensorfw.conf`: repowerd after
  sensorfwd (stone's drop-in), and `sensorfwd.service.d/zz-giuliac-timeout.conf`: sensorfwd's
  start timeout 30 s, so the wait cannot hold the screen for 90 s.

Live (the config directory bind-mounted from a copy in `/run`, repowerd restarted):
`getBrightnessParams` returns `(16, 10, 255, 102, true)` (dim, minimum, maximum, default,
automatic brightness supported). After "Adjust automatically" was switched on, the panel went
from 161 to 1474 of 4094 (about 92 of 255, the curve's value at the room's 175 lux) within half a
second. The maintainer turned the room's lights off and on again: automatic brightness follows
the light.

Image with it: `ubuntu.img` `8224f862...`, `userdata-ut.img` `59a88fec...` (the config and both
drop-ins in the image); sent over USB, checksum matched. To check after its reboot: repowerd
starts after sensorfwd, `getBrightnessParams` ends in `true`, automatic brightness and proximity
in calls work without the live copy.

### After the reboot into `8224f862...` (2026-11-26)

- sensorfwd ready at 9.76 s, repowerd started at 9.77 s (after it, through the drop-in);
  `getBrightnessParams` `(16, 10, 255, 102, true)`; automatic brightness on from boot.
- The sensorfwd debug drop-in is gone (log level `warning`).
- The clock and the journal as at the boot before; haptics, Bluetooth, usb-moded, adb and Wi-Fi
  up. Failed units: `apparmor`, `biometryd` (items 10 and 6) and `console-setup` (fails on every
  boot: it writes its cache into the read-only `/etc`; it only sets the text console's font).
- The maintainer: the compass points north correctly.

### GNSS (2026-11-26)

What is seen: outdoors, Pure Maps (slim) found no position (the maintainer).

The stack: `lomiri-location-service` (`gps::Provider`) through Halium's
`libubuntu_application_api.so`, which here takes its AIDL backend
(`ubuntu_application_gps_aidl`: "AIDL GNSS backend initialized successfully", capabilities
`0x6763`) to the vendor's `android.hardware.gnss-aidl-service-qti`. On stone the same library
used its HIDL backend. `loc_launcher` and `xtra-daemon` (Qualcomm's assistance agent: network
time and XTRA orbit data) run without `persist.sys.xtra-daemon.enabled` set.

Checked:
- During the walk the engine ran about 2 min 20 s (from Pure Maps' start to its stop). Pure
  Maps had its permission (trust store, granted at 21:44).
- Indoors, a 75 s session through QtPositioning: about 1000 satellite sentences, 74 satellite
  reports, no position (none expected indoors). The engine tracks GPS, GLONASS, Galileo and
  BeiDou at up to 29 dB-Hz, and the satellites have elevation and azimuth (for example GPS 06 at
  69°, 034°): the engine already has orbit data and time. Stone's engine had neither (all
  satellites at 00/000), which was its fault.
- Only the satellite sentences reach the service; the position comes through `gnssLocationCb`,
  which the bridge has. The bridge also handles the AIDL `IGnssPsds` (XTRA), `IAGnss` and
  `IAGnssRil`. lomiri-location-service was never asked for time or XTRA data.
- No XTRA download is recorded (`xtra.sqlite` only holds the modem's boot time), and
  xtra-daemon logs almost nothing at this vendor's log level. Names resolve inside the
  container (without `dnsproxyd`), and the XTRA and time servers answer.
- The network state, as on stone: the AIDL `IGnss.getExtensionAGnssRil` (transaction 11) and
  `IAGnssRil.updateNetworkState(NetworkAttributes)` (transaction 4; the parcelable: size,
  `networkHandle`, `isConnected`, `capabilities` 3 = not metered, not roaming, `apn`) as phablet
  through python3-gbinder: accepted (exception 0). No XTRA connection followed in the next
  session.
- Restarting lomiri-location-service loses its trust agent: the user's
  `lomiri-location-service-trust-stored.service` registers with the service once, and after a
  service restart every client gets "Client lacks permissions" until that user unit is restarted
  too.

Next: a longer outdoor run without the computer. `tools/phone-debug/gnss-capture.sh` (run with
`systemd-run --user`, so it survives the cable being pulled) holds a session through
`tools/phone-debug/gnss-monitor.qml` (stone's, changed to never print coordinates) and saves
the monitor's lines, the satellite sentences, the HAL's and xtra-daemon's logcat lines and
xtra-daemon's connections. The service runs with `GLOG_v=200` through a drop-in in `/run` (gone
at the next reboot).

Outdoor run (22:05, 15 min capture; the maintainer walked in the backyard, in the rain):
- First fix 32 s after the session started, accuracy 4 to 10 m, about 2 updates a second.
  The maintainer: Pure Maps finds the position, and the speed is right.
- So GNSS works without assistance data; the first walk (about 2 min 20 s) most likely ended
  too soon, or the sky was too blocked.

XTRA (orbit data from the network, a first fix in seconds instead of half a minute):
- After the `updateNetworkState` call above, xtra-daemon asked for data with `isCon:1`, but
  "DNS resolution on path1.xtracloud.net failed with ret code 11": the test had given the network
  a made-up `networkHandle` (100), and Qualcomm's network layer (`libpal_net_if.so`) resolves on
  that network. Reported again as disconnected, then connected with `networkHandle` 0 (the default
  network): xtra-daemon connected to the XTRA server at once (TCP 443).
- But the download stops after the TLS handshake (5052 bytes received, 288 sent, then nothing).
  `libpal_net_if.so` checks the server's certificate chain against a root certificate it asks
  for from `vendor.qti.hardware.cacert@1.0::IService/default` (HIDL, declared in the vendor
  manifest), and waits for the answer. That service is `/vendor/app/CACertService/CACertService.apk`,
  a Java app; there is no Android framework under Halium, so it never runs. There is no
  certificate directory fallback (the vendor's `XTRA_CA_PATH=/usr/lib/ssl-1.1/certs` does not
  exist in the container either).
- The interface: `IService.getCertificates(vec<uint8> query, IServiceCallback callback)` and
  `IServiceCallback.onCertificatesReceived(vec<Certificate>)`. A small replacement service
  could answer from Ubuntu's own CA certificates.

The rest of the outdoor capture (`gnss-capture.sh`, 900 s): a valid position in 867 of the
900 s. Outdoors (22:05 to 22:08) the engine saw up to 14 GPS, 8 GLONASS, 9 Galileo and 10
BeiDou satellites, about 30 of them at 30 dB-Hz or more; after the maintainer came back in, it
kept the fix on a few.

### XTRA: the two services (2026-11-26)

The maintainer asked for both.

The certificate service, `usr/libexec/giuliac/gnss-cacert.py` with
`giuliac-gnss-cacert.service` (`User=radio`):
- What CACertService.apk does, read from its bytecode with the SDK's `dexdump`:
  `getCertificates` (transaction 1, oneway) receives the DER encoding of a root certificate's
  subject name and a callback; `CACertServiceImpl.getCertificatesFromDn` returns every
  certificate in Android's store (`AndroidCAStore`) with exactly that subject, through
  `onCertificatesReceived` (transaction 1, oneway).
- `struct Certificate { vec<uint8> encodedCert; string alias; }`: the certificate (DER) at
  offset 0, the alias at 16, their buffers in that order (from
  `Certificate.readEmbeddedFromParcel`; `dexdump` lists the fields by name, which first gave
  the wrong order).
- The stand-in answers from Ubuntu's `/etc/ssl/certs/ca-certificates.crt` (120 certificates),
  with Android's alias form `system:<old OpenSSL subject hash>.0` (checked against `openssl
  x509 -subject_hash_old`). python3-gbinder cannot write a vector of structs holding a string
  and a vector, so it uses libgbinder through ctypes.

Live:
- xtra-daemon had been waiting for the service since its first download attempt (HIDL waits
  for a declared service: "Waited one second for vendor.qti.hardware.cacert@1.0::IService/default").
  Seconds after the stand-in registered, it asked twice for the same root (136 bytes; COMODO
  RSA Certification Authority, `system:d4c339cb.0`), and the engine logged `injectXtraData`;
  `xtra.sqlite` now records the download (`xtradownloadtime`).
- But that first version had the struct's fields in the wrong order: `hw-Parcel: Buffer length
  18 does not match expected size 17` (the alias read as the certificate vector), the client
  gave up waiting after 3 s ("Query cert txn id: 1, cb txn id: 0", "Store ctx or trust store
  null"), and the download went through anyway: Qualcomm's code carries on when it gets no
  certificate.
- With the order fixed, a test client through libgbinder (`getCertificates` for that subject)
  reads back one element: certificate 1500 bytes, the same as in the bundle and with the
  subject asked for, alias 17 characters plus its NUL.
- Killing xtra-daemon does not bring it back (loc_launcher does not restart it); restarting
  `loc_launcher` through Android's init does.

The network state, `usr/libexec/giuliac/gnss-netstate.py` with `giuliac-gnss-netstate.service`
(`User=radio`): stone's `gnss-netstate.py` for the AIDL HAL (`getExtensionAGnssRil` 11,
`updateNetworkState` 4), `networkHandle` always 0, not metered for Wi-Fi and Ethernet, as not
roaming. As `radio`: "start: 802-11-wireless/70 -> updateNetworkState(connected=True,
capabilities=3)", then again on the HAL's registration notice.

Image with both: `ubuntu.img` `37110c5e...`, `userdata-ut.img` `399f2a02...` (both scripts,
both units, enabled for `multi-user.target`); sent over USB, checksum matched. To check after
its reboot: both services active, the network state sent at start, the certificate service
registered before xtra-daemon's first download, and that download answered with a certificate
(no `hw-Parcel` error, no "trust store null").

### After the reboot into `37110c5e...` (2026-11-26)

- `giuliac-gnss-cacert` registered at 5.6 s; `giuliac-gnss-netstate` sent the state at 8.0 s
  (not connected), again on the HAL's registration, and connected over Wi-Fi at 17.6 s.
- At 132.9 s xtra-daemon fetched the network time ("NTP download req ... connSrc conn-hal",
  "Sntp time ... uncertainty:59") and injected it into the engine (`LocSvc_IzatApiV02`: time,
  uncertainty 59 ms, `timeSrc: 3`). For that it asked the certificate service for the same root
  (`system:d4c339cb.0`), and this time took the answer: no `hw-Parcel` error, no wait timeout,
  no "trust store null". So the corrected reply works with the vendor's own client, and nothing
  had to be cleared to test it.
- The XTRA file itself was not due again (last downloaded at 22:16:25, with the first version);
  the next download goes through the same path.
- sensorfwd, repowerd (automatic brightness), lomiri-location-service, hfd-service and
  bluebinder active; the failed units as before (`apparmor`, `biometryd`, `console-setup`).
  The `GLOG_v` test drop-in is gone with the reboot.

Item 5 status: rotation, proximity, light sensor and automatic brightness, compass, gyroscope
readings and GNSS work; XTRA assistance (time and orbit data) works through the two services.

## 6. Fingerprint

Goal: enrolling a fingerprint in System Settings and unlocking with it in Lomiri. The sensor is
under the display (optical), so this is the hard case: an optical sensor lights the finger with
the screen. On Android, SystemUI draws a bright spot over the sensor, switches the panel to high
brightness mode (HBM) while the finger is down, and tells the HAL when the light is on.

What is seen (stage 2): `biometryd.service` fails at every boot.

On the phone (2026-11-26):
- biometryd 0.4.0 (packaged): "dlopen failed: library "libbiometry_fp_api.so" not found", then
  a crash (SIGSEGV), five times, then systemd gives up. 0.4.0 reaches the HAL through that
  Halium bridge library, and this Halium system image has none.
- The vendor side: OnePlus's `fps_hal` (`/odm/bin/hw/vendor.oplus.hardware.biometrics.fingerprint@2.1-service_uff`,
  `class late_start`, user `system`) runs and declares AIDL
  `android.hardware.biometrics.fingerprint.IFingerprint/default` version 3 (the interface with
  the under-display calls). A Goodix optical sensor: `persist.vendor.fingerprint.fp_id`
  `G_OPTICAL_JV0301`, `persist.vendor.fingerprint.brightness.strategy` `hbm`; its kernel
  driver is `oplus_bsp_uff_fp_driver`. Its init script gives the HAL
  `/sys/kernel/oplus_display/hbm` and `nit_brightness`.
- `getSensorProps` (python3-gbinder as phablet): sensor type 3 (`UNDER_DISPLAY_OPTICAL`),
  strong, at most 5 per user; one location: x 632, y 2520, radius 97 px, round;
  `halHandlesDisplayTouches` true (the HAL learns of the finger from the touch firmware itself,
  nobody has to send `onPointerDown`); `halControlsIllumination` false (the UI has to light the
  spot).
- The kernel has OnePlus's display and touch hooks for it: `/sys/kernel/oplus_display/`
  (`hbm`, `dimlayer_hbm`, `fp_state`, `notify_fppress`, ...) and `/proc/touchpanel/`
  (`fingerprint_trigger`, `fingerprint_active`, ...).

What Ubuntu Touch has for under-display sensors (24.04-2.x, and the same in Lomiri main):
- biometryd main (0.4.1, not packaged yet): a libgbinder backend for HIDL and AIDL, which
  reports the sensor type and has `onPointerDown`/`onPointerUp` (D-Bus `SendFingerDown`);
  `onUiReady` is only defined, never sent.
- repowerd: `setHighBrightnessModeEnabled` on D-Bus, writing the sysfs file the device info
  names (`HBMSysfsPath`; unset here: "HBM support disabled").
- Lomiri (Volla's `UDFPSDimmer.qml`): while repowerd's HBM is on, the screen is covered 90 %
  black with a white circle at `udfpLocationX`, `udfpLocationY`, `udfpSensorRadius` (device
  info).
- Nothing switches HBM or reports the finger: neither Lomiri nor anything else in the image
  calls `setHighBrightnessModeEnabled` or `SendFingerDown`. Here the HAL notices the finger
  itself, so what is missing is a bridge from the HAL's finger events to HBM (and Lomiri's
  spot) and back.

biometryd main: `tools/biometryd/build.sh` (stone's Docker cross-build at the same commit
`1005154b`, without stone's AppArmor label patch: this kernel gives D-Bus the callers' labels,
`GetConnectionCredentials` has `LinuxSecurityLabel`). Output in
`overlay/system/usr/lib/giuliac/biometryd/`: `biometryd` `55975e1c...` (the same as stone's),
`libbiometry.so.2` `deaafb59...`. Live through a drop-in in `/run`: it runs, `list-devices`
reports the libgbinder android device, and the HAL logged "createSession success".

Note: AppArmor profiles do not load at all yet (item 10), so every app is unconfined, and
biometryd's rule (only unconfined callers are trusted) protects nothing until that is fixed.

### Enrollment: the auth token (2026-11-26)

First try in System Settings: "Sorry, the reader doesn't seem to be working". The HAL logged
`generateChallenge`, then nothing. `biometryd enroll --device=android` (run as root with the
daemon stopped; with `--user` it crashes on a map lookup) showed "AIDL transaction returned
exception -8" (`EX_SERVICE_SPECIFIC`), and the gatekeeper logged `IKMHal_sendCmd failed with
rsp_header->status: -10020`.
- python3-gbinder on `android.hardware.gatekeeper.IGatekeeper/default`: `enroll` works (status
  0, a secure user id and a 58 byte handle); `verify` throws service specific error -1.
- `verify` signs the hardware auth token that enrollment needs, with a key the secure apps
  agree on at boot: Android's keystore2 runs that HMAC key agreement over every
  `android.hardware.security.sharedsecret.ISharedSecret` instance. This Halium system image has
  no keystore2 (no binary, no init service), so the key was never agreed.
- By hand: `getSharedSecretParameters` (transaction 1) from `ISharedSecret/default` (KeyMint: 32
  byte seed and nonce) and `/strongbox` (throws: StrongBox is on the secure element, through
  OMAPI, an Android service: "Failed to connect to OMAPI"), then `computeSharedSecret`
  (transaction 2) on KeyMint with its own parameters only, as keystore2 leaves out a failing
  instance. Afterwards `verify` returns an auth token, and the enrollment reached the sensor's
  trusted app: "check token OK", "fp_enroll_start"; the HAL put the touch panel into fingerprint
  mode.
- (python3-gbinder notes: `append_int32` takes unsigned values; this interface's `byte[]` are not
  nullable, `UNEXPECTED_NULL` for -1; `read_byte_array` fails on an empty array.)

### Enrollment: the light (2026-11-26)

With the token, every touch went the same way: the touch controller reported the finger to the
HAL (`handleTouchDownEvent`, `FP_EVENT_TP_TOUCHDOWN`), the HAL waited for "UI ready" (the spot
is lit) up to 500 ms ("waitUiready take time 502 ms"), the capture failed (errno 15001, or
"finger up too fast"), and after a few the HAL ended with `onError(2)` (unable to process), which
Settings shows as the red cross.

How the light works on this phone (OnePlus's display driver, source in
`third_party/kernel/sm8650-modules/qcom/opensource/display-drivers/oplus/oplus_onscreenfingerprint.c`):
- `fp_type` 144 (0x90): bit 4, local HBM (the panel controller lights the spot itself, at high
  brightness), and bit 7; not bit 10 (local HBM unlocking acceleration).
- The driver switches local HBM on, and sends UI ready to the fingerprint driver, only for a
  frame whose connector property `HBM_ENABLE` carries the dim layer or finger press layer flag.
  On Android SurfaceFlinger sets it through the display HAL when the fingerprint layer is
  shown; Mir never sets it. Writing `notify_fppress` alone changes nothing (tried: the driver
  logs `oplus_ofp_fp_press:1`, no light).
- Writing 1 to `/sys/kernel/oplus_display/hbm` on this panel sends the panel's "local HBM
  pressed icon on" command directly (`oplus_ofp_set_hbm_attr`), with no layer, but sends no UI
  ready. (With the screen off it refuses: "panel is not initialized".)
- The HAL's AIDL `ISession.onUiReady()` is an empty stub (it logs "[onUiReady] enter" at verbose
  level and returns OK; read from the disassembly of the stripped HAL binary). So a biometryd
  patch that sent `onUiReady` (tried, `HAL handles display touches: yes, HAL controls
  illumination: no` read from SensorProps) changed nothing, and was dropped.
- The HAL takes UI ready only from the fingerprint driver (`oplus_bsp_uff_fp_driver`), over
  netlink protocol 25 (`NETLINKROUTE`); the HAL's socket has port 1473 (its pid in the
  container). The message is `struct fingerprint_message_t { int module; int event; int
  in_size; char in_buf[128]; int out_size; char out_buf[128]; }` with module `E_FP_LCD` (1) and
  event `E_FP_EVENT_UI_READY` (6) or `E_FP_EVENT_UI_DISAPPEAR` (7)
  (`secure/biometrics/fingerprints/bsp/uff/driver/fp_netlink.c`). Root may send to another
  socket's port.
- The touches: during enrollment and authentication the touch driver reports a finger on the
  sensor to the display driver, which logs "[OFP]...tp touchdown" / "tp touchup"
  (`oplus_ofp_touchpanel_event_notifier_call`). `/proc/touchpanel/fingerprint_active` stays 0,
  and some `/proc/touchpanel` files block when read.

The helper, `usr/libexec/giuliac/udfps-illumination.py` (live as root for now): it follows
`/dev/kmsg` for those touch lines; on touchdown it writes 1 to `notify_fppress` and `hbm`, waits
20 ms, and sends the UI ready message to the HAL's netlink port; on touchup 0 to both and UI
disappear; and the same after 2 s without a touchup (when the HAL ends an operation no touchup
comes, and the first version left the spot lit until the screen was locked).

Live: the maintainer saw the glow; with the netlink message "waitUiready take time 10 ms" (13 ms
at most), every capture `onAcquired(acquired=1)` (good), and the maintainer: "A finger is
successfully added." Unlocking did not work yet: AccountsService
`EnableFingerprintIdentification` is false, so Lomiri never asked biometryd to identify (the HAL
logged no authentication).

### Unlock: Lomiri's Biometryd module (2026-11-26)

With fingerprint unlock turned on in Settings (`EnableFingerprintIdentification` true), the lock
screen still did not glow and did not unlock; the HAL only saw template listings and a cancel,
never `authenticate`, and Lomiri logged nothing about fingerprints.
- Lomiri starts identifying only while `Biometryd.available` is true (`Greeter.qml`, `idEnabled`).
- Lomiri's Biometryd QML module (packaged libbiometry 0.4.0, `plugin.cpp`) looks for biometryd on
  D-Bus once, when the singleton is first created; if that fails it falls back to a dummy service
  with `available` false, for good.
- At this boot Lomiri started at 13.2 s, while the packaged biometryd was crash looping; the
  working daemon only came later, by hand. System Settings, started after it, works.

So the fix is the image, with biometryd main from boot and the session started after it:
- `usr/lib/systemd/system/biometryd.service.d/zz-giuliac-biometryd.conf`: `ExecStart` the daemon
  from `usr/lib/giuliac/biometryd/` (stock main: the `onUiReady` patch was dropped), line
  buffered (`stdbuf -oL -eL`; under systemd its messages had stayed in the stdio buffer), after
  the key agreement, `TimeoutStartSec=30`. biometryd main takes its D-Bus name even before the
  HAL is up and attaches it when it registers (upstream `c625d2b`).
- `lightdm.service.d/zz-giuliac-biometryd.conf`: `After=biometryd.service`.
- `giuliac-keymint-shared-secret.service` (`usr/libexec/giuliac/keymint-shared-secret.py`):
  the key agreement, once at boot, before biometryd (tested live: "shared secret agreed by
  default", then a gatekeeper `verify` returns a token).
- `giuliac-udfps-illumination.service` (root, `Restart=always`): the helper.

Not covered yet: the screen off. The panel refuses the local HBM command while it is off
("panel is not initialized"), and whether the touch panel reports a finger on the sensor with
the screen off has not been looked at.

Image with all of it: `ubuntu.img` `a9585da6...`, `userdata-ut.img` `513648c0...`; sent over USB,
checksum matched. To check after its reboot: the key agreement, biometryd main with the HAL,
lightdm after biometryd, the helper running; the enrolled finger still listed (the templates are
in the HAL's `/data/vendor_de/0/fpdata/`); the lock screen glows and unlocks.

### After the reboot into `a9585da6...` (2026-11-26)

- `giuliac-keymint-shared-secret` 5.5 s ("shared secret agreed by default"), biometryd waited for
  the HAL and had it at 8.3 s, lightdm after it. Failed units: `apparmor` and `console-setup`
  only (biometryd no longer fails).
- The maintainer: it glows, but always fails; sometimes the glow stays after the finger lifts.
- The HAL: captures are good, and the trusted app matches the finger (`matched(1 ...)`,
  compare scores 0.62 to 0.74, `is_accepted1`); about 10 ms later a cancel comes in
  (`onError(5)`). Lomiri: "Failed to identify user by fingerprint: fingerprint reader is
  locked". That is Lomiri refusing a successful match outside a lock screen: right after a boot
  the first unlock is a login (`isLockscreen` false), and Lomiri only takes a fingerprint when
  locking a running session (`secureFingerprint`), as Android asks for the PIN after a restart.
  Then it restarts identification, which is the cancel.
- The helper's first start failed ("Protocol not supported", 7.7 s): netlink protocol 25 only
  exists once the HAL has started the driver's netlink; systemd restarted it. Now the socket is
  opened when first needed.
- The glow that stayed: the kernel logs "tp touchup" only while the touch panel is in
  fingerprint mode, and the HAL switches it out as soon as a capture is done, so the lift was
  often not logged and the spot stayed lit until the 2 s timeout. The helper now also reads the
  touchscreen and switches off once no contact is near the sensor (2.5 radii). Live by a bind
  mount over the image's file.

Live, after unlocking with the passcode once: the maintainer: the correct finger unlocks, a wrong
one does not, and the glow no longer stays. Lomiri: "Identified user by fingerprint: 32011"
(23:47:19, 23:47:25), `FINGER_NOT_RECOGNIZED` for the wrong finger (23:47:23, 23:47:24); the
helper: every lift "finger left the sensor: off".

Item 6 status: enrollment in System Settings and unlocking on the lock screen work (after the
first unlock with the passcode after a boot, by Lomiri's design). Open: unlocking with the screen
off (done since: see "Screen off, and haptic feedback"); the fingerprint for app
authentication prompts (not tested).

Image with the helper's fix: `ubuntu.img` `240862cd...`, `userdata-ut.img` `7a94da52...`; sent
over USB, checksum matched. To check after its reboot: the helper starts once (no "Protocol not
supported"), unlock and the glow as above.

### After the reboot into `240862cd...` (2026-11-27)

- The key agreement at 5.5 s, the helper started once (5.5 s, no "Protocol not supported"),
  biometryd with the HAL at 8.0 s, lightdm at 8.15 s after it. GNSS, sensors, repowerd,
  hfd-service and bluebinder active; failed units `apparmor` and `console-setup` only.
- A bug in the helper: "UI disappear sent to 2903", the helper's own pid. Once the helper has
  opened its netlink socket (bound with port 0, so the kernel gives it the process id), that
  socket is listed on protocol 25 too, and the lookup could take it instead of the HAL's (1565
  this boot), so UI ready could go to the helper itself. Now the socket is opened first and its
  own port left out. Checked live: "own 7351 HAL 1565"; live by a bind mount.

Image with the fix: `ubuntu.img` `76ed545f...`, `userdata-ut.img` `381185f4...`; sent over USB,
checksum matched.

### Screen off, and haptic feedback (2026-11-27)

The maintainer: neither unlocking with the screen off nor haptic feedback on unlock works.

Why:
- Lomiri identifies only while `Powerd.status === Powerd.On` (`Greeter.qml`, `idEnabled`): when
  the screen goes off it cancels the operation, so the HAL is not listening and the touch panel
  leaves fingerprint mode.
- Lomiri's fingerprint code plays no haptics (the PIN pad, notification buttons and launcher
  use `Haptics.play()`).
- The touch driver can report a finger on the sensor with the screen off
  (`hbp_device.c`, `hbp_fingerprint_report` with source 0, "screen off fingerprint down", while
  the HAL has fingerprint mode on), but the panel cannot light the spot while it is off.

Waking the screen from the helper: repowerd's
`com.canonical.Unity.Screen.setScreenPowerMode("on", 4)` (the notification reason) works from
root (reason 0 does not). Measured from the call: the panel on (`power_status` "kernel power :2",
`OPLUS_DISPLAY_POWER_ON`) at 244 ms, the backlight from 262 ms. With 20 ms to settle, UI ready
can come at about 290 ms, inside the HAL's 500 ms.

Changes:
- `patches/lomiri/0001-Greeter-fingerprint-with-the-screen-off-and-haptic-feedback.patch`,
  applied by `tools/build-rootfs.sh` to the root filesystem's `Greeter.qml` (no fuzz: a changed
  Lomiri stops the build), into the image as a generated file:
  - identification also while the screen is off;
  - a failure while the screen is off neither counts towards the five failure lockout nor
    vibrates (a finger or cloth on the sensor in a pocket: there repowerd does not wake the
    screen for a notification while the proximity sensor is covered);
  - `Haptics.play()` on success (10 ms, which hfd-feedback plays as the vendor's CLICK, as the
    keyboard), `Haptics.play({ duration: 80 })` on a failure with the screen on.
- The helper: on a touchdown with the panel off it wakes the screen and waits (at most 450 ms)
  for the panel and the backlight before lighting; the touchscreen check only turns the spot off
  once it has seen the finger on the sensor since it was lit (after a wake, the first reports can
  come without it). Live by the bind mount.

Image with both: `ubuntu.img` `cf9a4519...`, `userdata-ut.img` `05e9d608...` (the patched
`Greeter.qml` checked in it); sent over USB, checksum matched. Lomiri reads it at its start, so
the test needs the reboot.

### After the reboot into `cf9a4519...` (2026-11-27)

- Boot as before (the fingerprint services active; failed units `apparmor`, `console-setup`).
- The maintainer: both work. The helper: "finger down: woken in 257 ms, lit, UI ready ...
  (311 ms)" (241 to 257 ms over three wakes), then Lomiri "Identified user by fingerprint: 32011"
  about 110 ms later; with the screen on 24 to 28 ms; `FINGER_NOT_RECOGNIZED` for the wrong
  finger.
- But after a wrong finger, most of the shell's haptics (not the keyboard, a separate process)
  became the long buzz. Lomiri's `Haptics.play(customEffect)` (Lomiri.Components 1.1
  `Haptics.qml`) writes the custom values into the one shared `HapticsEffect` and puts the old
  ones back only when it reports `Stopped`; here that did not come, so the 80 ms stayed for
  every later `Haptics.play()`. The patch now gives the failure buzz its own `HapticsEffect`
  (QtFeedback 5.0, the same values as Lomiri's except the duration); success keeps
  `Haptics.play()`.

Image with it: `ubuntu.img` `90416413...`, `userdata-ut.img` `7831023b...`; sent over USB,
checksum matched.

### After the reboot into `90416413...` (2026-11-27)

- The key agreement at 5.3 s, biometryd with the HAL at 8.0 s; GNSS, sensors, repowerd,
  hfd-service and bluebinder active; failed units `apparmor` and `console-setup` only.
- The maintainer enrolled a second finger, and: "everything about the fingerprint sensor works
  nicely" (the haptics too). The HAL holds two templates (`/data/vendor_de/0/fpdata/`). Lomiri:
  "Identified user by fingerprint: 32011" for the enrolled fingers, `FINGER_NOT_RECOGNIZED` for
  others; no QML errors from the new `HapticsEffect`.

Item 6 status: done. Enrollment in System Settings, lock screen unlock with the screen on or off,
haptic feedback. The pieces: `giuliac-keymint-shared-secret.service` (the key agreement
keystore2 would run), biometryd main (`tools/biometryd/`, `biometryd.service.d`, lightdm after
it), `giuliac-udfps-illumination.service` (the panel's local HBM spot, the screen woken, and the
fingerprint driver's UI ready message to the HAL) and the Lomiri patch (`patches/lomiri/`).
Not tested: the fingerprint for app authentication prompts. For upstream: the Lomiri patch;
biometryd's `onUiReady` being a no-op on OnePlus's HAL is worth a note there.

## 7. Cameras

What is seen (the maintainer, 2026-11-27): both cameras work, with photos and video recording, and
the flash works. Two things do not: the Flashlight switch in the battery indicator does nothing,
and there is no 60 fps video (the phone records 1080p60 and 4K60 on Android).

### The Flashlight switch (2026-11-27)

- `ayatana-indicator-power` 24.5.2 (`src/flashlight.c`) finds a Qualcomm torch:
  `/sys/class/leds/led:torch_0/brightness` with the switch `led:switch_0/brightness`, and turns it
  on by writing 255 to the torch and 1 to the switch (on Qualcomm's flash LEDs the switch is what
  fires them). All of them belong to the PM8550 flash driver
  (`c42d000.qcom,spmi:qcom,pm8550@1:qcom,flash_led@ee00`): `led:torch_0` to `_3`,
  `led:switch_0` to `_2`, `led:flash_0` to `_3`.
- The files are root's, 0644, and the indicator runs as phablet, so its writes failed (stone's
  flash had no LED class device at all and needed a bridge to the camera HAL; not here).
- The same writes as root are accepted (`led:torch_0` reads back 127). With the torch and switch
  files writable for the phablet group, the maintainer: the switch turns the torch on and off.
- Fix: `usr/lib/udev/rules.d/70-giuliac-torch.rules`: `led:torch_N` and `led:switch_N`
  `brightness` group phablet, 0664 (the `led:flash_N` files stay root's). Tested live with the
  rule in `/run/udev/rules.d` and replayed add events.

### 60 fps video (2026-11-27)

The stack: the camera app (`camera.ubports` 4.2.1, preinstalled click) uses QtMultimedia with
`cameraplugin-aal` (`libaalcamera.so`, source `qtubuntu-camera`), which uses Halium's
`libcamera_compat_layer.so` and Android's MediaRecorder: Camera API 1 in the container.

Each layer:
- The HAL (`dumpsys media.camera`): both cameras list the target fps ranges (10,10) (15,15)
  (10,24) (24,24) (10,30) (30,30) (10,60) (60,60); the rear's minimum frame duration is 16.67 ms
  (60 fps) at 1280x720, 1920x1080 and 3840x2160, the front's at 1280x720 and 1920x1080.
- Camera API 1 (through the compatibility layer, `tools`-less test with ctypes on `libcamera.so.1`,
  with the hybris TLS tunable): `preview-fps-range-values` up to (60000,60000),
  `preview-frame-rate-values` 10,15,24,30,60, video sizes up to 4096x3072 with 3840x2160.
  `android_camera_set_preview_fps(60)` is taken: the camera's own parameters then read
  `preview-frame-rate=60`, `preview-fps-range=10000,60000`.
- The plugin: `AalVideoEncoderSettingsControl::supportedFrameRates()` returns a fixed 15 and 30
  ("FIXME get data from android"), so a 60 fps request is dropped; the default is 30.
- The app: no frame rate setting at all (resolution and quality only; the bitrate goes by
  resolution, at most 35 Mbps, 48 Mbps for high quality, for 2160p).
- Android's MediaRecorder clips the frame rate to the camcorder profile
  (`ro.media.xml_variant.profiles` `_pineapple`: `/vendor/etc/media_profiles_pineapple.xml`):
  `VideoEncoderCap` h264 and hevc both `maxFrameRate="30"` (h264 up to 7680x4320, 105 Mbps;
  high frame rate mode, slow motion, up to 120 fps at 1080p). The encoders themselves
  (`media_codecs_pineapple.xml`, `c2.qti.avc.encoder`, `c2.qti.hevc.encoder`) list frame rates
  up to 480 and performance points of 3840x2160 at 120 and 1920x1080 at 240 to 480. So the 30 is
  the camcorder profile's limit, not the encoder's (OnePlus's own camera records through its own
  pipeline, not MediaRecorder).

The maintainer's choice: raise the camcorder profile's limit in a copy (a deliberate change to one
vendor software limit; the encoder and sensor limits are unchanged).

Changes:
- `usr/share/halium-overlay/vendor/etc/media_profiles_pineapple.xml`: the vendor's file with
  `maxFrameRate` 60 instead of 30 in the h264 and hevc `VideoEncoderCap`, nothing else changed.
- `tools/qtubuntu-camera/` (`build.sh`, `Dockerfile` on top of tools/biometryd's image,
  `qtubuntu-camera-0001-Offer-60-fps-for-video-recording.patch`): qtubuntu-camera at `a1674289`
  (the packaged `cameraplugin-aal` 0.5.1's commit), cross-built with Debian's
  `aarch64-linux-gnu-qmake`, `supportedFrameRates()` 15, 30 and 60. Output
  `usr/lib/aarch64-linux-gnu/qt5/plugins/mediaservice/libaalcamera.so` (`94b4d0ae...`), over the
  packaged one. (There is no arm64 emulation on the build computer, hence the cross build.)
- `patches/camera-app/0001-Video-frame-rate-option-30-or-60-fps.patch`, applied by
  `tools/build-rootfs.sh` to the camera app's `ViewFinderOverlay.qml` (no fuzz): a video
  setting, 60 fps or 30 fps (default), shown as "60 fps"/"30 fps", bound to the recorder's
  `frameRate`; the bitrate one and a half times the app's for 30 fps.

Live (the plugin and the app file bind-mounted on the Ubuntu side; the profile bind-mounted in
the container from `/data/local/tmp`):
- First try: still 30. The plugin and the app passed 60 ("Intended video encoding frame rate
  (60 fps) is too large and will be set to (30 fps)"), the camera HAL "SetMaxFPS() MaxFPS: 30".
  The recorder runs in Halium's `camera_service` (not Android's mediaserver, restarted in vain),
  which had read the profile at its start, before the mount. Restarted it (in the image the
  overlay is mounted before Android starts).
- Second try: the camera HAL "MaxFPS: 60", no clipping. The files (read on the phone from their
  MP4 headers, `stts`): 3840x2160 H.264, 534 frames in 8.91 s, 59.96 fps (16.67 ms frames),
  65.3 Mbit/s; 1920x1080, 706 frames in 11.77 s, 59.97 fps, 13.5 Mbit/s. Before: 29.88 and
  29.93 fps. The maintainer: much smoother.
- Not tried yet: the front camera at 60 fps; a 60 fps recording in poor light (the camera picks
  the (10,60) range, so it may slow down in the dark).

Image with the Flashlight rule and 60 fps: `ubuntu.img` `4a066f23...`, `userdata-ut.img`
`b4aa66c4...` (the app file, the udev rule, the profile and the plugin `94b4d0ae...` checked in
it); sent over USB, checksum matched. To check after its reboot: the Flashlight switch without
the live permissions, 60 fps without the live mounts and the `camera_service` restart.

### After the reboot into `4a066f23...` (2026-11-27)

- `led:torch_N` and `led:switch_N` `brightness` root:phablet 0664 from boot (`led:flash_N` root's,
  0644).
- The profile copy mounted by the Halium overlay (`/android/vendor/etc/media_profiles_pineapple.xml`
  from `/usr/share/halium-overlay/...`), the container sees the two `maxFrameRate="60"`;
  `camera_service` running (started after the overlay, so it reads the copy).
- The plugin (`94b4d0ae...`) and the app's `ViewFinderOverlay.qml` are the image's files.
- Fingerprint, GNSS, sensors, repowerd, hfd-service and bluebinder active; failed units
  `apparmor` and `console-setup` only.

### The front camera, and hardware video decoding (2026-11-27)

- Hardware video decoding: playing the recordings used Qualcomm's H.264 decoder
  (`c2.qti.avc.decoder`, logcat "Created component [c2.qti.avc.decoder]"), not Android's software
  one.
- The front camera with 60 fps set: 1920x1080, 141 frames in 4.24 s, 33.26 fps (frames about
  30 ms apart), while the rear's at the same time were 59.81 and 60.01 fps. The maintainer: the
  front sensor has no 60 fps mode (on Android it records at 30 only), though the HAL lists 60
  fps frame durations for it. So the camera app patch now uses 30 fps on the front camera
  whatever the setting (`camera.position === Camera.FrontFace`), hides the setting there, and
  applies the 60 fps bitrate only when 60 is in use.
- Live (the app file bind-mounted): the setting hides on the front camera and comes back on the
  rear; rear 1920x1080 59.97 fps 14.4 Mbit/s, front 1920x1080 29.69 fps 10.5 Mbit/s.

Item 7 status: done. Both cameras, photos, video, flash, the Flashlight switch, 1080p60 and 4K60
on the rear camera, hardware video decoding. Not checked: 60 fps in poor light (the (10,60)
range may slow it down there).

Image with the front camera change: `ubuntu.img` `7ad82a25...`, `userdata-ut.img` `3400734a...`;
sent over USB, checksum matched.

## 8. The alert slider, IR, NFC

### The alert slider (2026-11-27)

What is seen: the three position alert slider does nothing.

The driver (OnePlus's `oplus_tri_key`, hall sensors; source in
`third_party/kernel/sm8650-modules/oplus/kernel/device_info/tri_state_key/`):
- the position in `/proc/tristatekey/tri_state`, readable by everyone: 1 top, 2 middle,
  3 bottom;
- on every change `report_key_value()` presses and releases `KEY_F3` on the input device
  `oplus,hall_tri_state_key` (it passes 1 to 3 as the value, which the input layer turns into
  1: pressed); the kernel logs "tri_key: report up/mid/down key successful!";
- the maintainer moved it bottom, middle, top, middle, bottom, twice: the kernel logged mid, up,
  mid, down each time. (A first 60 s event logger had ended before the moves.)

Ubuntu Touch has no notion of the slider. Its sound settings are AccountsService's
`com.lomiri.touch.AccountsService.Sound`: `SilentMode`, and `IncomingCallVibrateSilentMode` /
`IncomingMessageVibrateSilentMode` (vibrate in silent mode); System Settings and the sound
indicator use them.

Fix: `usr/libexec/giuliac/alert-slider.py` with `giuliac-alert-slider.service` (root), OnePlus's
meaning of the positions, for every user AccountsService knows:
- bottom, ring: `SilentMode` false, both vibrations in silent mode true (Ubuntu Touch's default,
  so that silent mode switched on from the indicator vibrates again);
- middle, vibrate: `SilentMode` true, both vibrations in silent mode true;
- top, silent: `SilentMode` true, both vibrations in silent mode false.
At start and after each `KEY_F3`, it reads the position file.

Live: "position 2, vibrate", "position 1, silent", "position 3, ring" for each move (a quick
move from top to bottom came as one change). The maintainer: the indicator shows the crossed out
speaker in the top two positions, with vibration in the middle one and none at the top, as
expected. (A first version left the vibrations off in the ring position after the silent one;
now set back.)

Image with it: `ubuntu.img` `baaca5e9...`, `userdata-ut.img` `1afb7850...`; sent over USB,
checksum matched. To check after its reboot: the service sets the slider's position at boot.

After the reboot into `baaca5e9...`: "start: position 3, ring" at 6.8 s; failed units `apparmor`
and `console-setup` only.

### The IR emitter (2026-11-27)

Unlike stone (the kernel's LIRC device `/dev/lirc0`, and a vendor HAL that could not drive it),
this phone has no LIRC device. It has OnePlus's own: `/dev/oplus_consumer_ir` (drivers
`oplus_ir_core`, `oplus_ir_spi`) and the AIDL HAL `android.hardware.ir-service.oplus`
(`vendor.ir-default`, user `system`), registered as `android.hardware.ir.IConsumerIr/default`.
- The node is `root:root 0600` on the Ubuntu side, but the container has its own `/dev`, where
  the vendor's `on boot` rules apply (`chown system system`, `chmod 0644`; the ODM's
  `init.oplus.sensor.rc` `chmod 0666`): `system:system 0666` there. So the HAL can use it.
- The HAL over `/dev/binder` as phablet: `getCarrierFreqs` (transaction 1) one range, 20000 to
  60000 Hz; `transmit(38000, [500, 500, 500])` (transaction 2) no exception, and the kernel
  logged `oplus_ir_spi: transmit for 1500 uS at 38000 Hz`. So it already works; nothing to fix
  below.
- Ubuntu Touch has no consumer IR API or remote app. The test tool: `usr/bin/giuliac-ir`, stone's
  `stone-ir` (the same commands: `info`, `samsung`, `samsung-tv KEY`, `nec`, `raw`, `-r N`) with
  the sending through the HAL instead of `/dev/lirc0`, so it needs no device permissions. Its
  encodings checked on the computer: Samsung 0x07/0x02 `E0E040BF`, NEC 0x04/0x08 `20DF10EF`.
  As phablet: `giuliac-ir info` "carrier 20000 to 60000 Hz"; `giuliac-ir nec 0x04 0x08`: the
  kernel "transmit for 68030 uS at 38000 Hz" (the whole NEC frame).

Result: `giuliac-ir samsung-tv power` (61.2 ms frame, the kernel "transmit for 61220 uS at
38000 Hz") turned the maintainer's Samsung TV off, the same TV as stone's test. Done. Not done:
a user facing remote app (Ubuntu Touch has none).

Image with `giuliac-ir`: `ubuntu.img` `d8849191...`, `userdata-ut.img` `6eed9b14...`; sent over
USB, checksum matched.

After the reboot into `d8849191...`: `/usr/bin/giuliac-ir` in place, the slider service "start:
position 3, ring"; failed units `apparmor` and `console-setup` only.

### NFC (2026-11-27)

What is seen: the phone reads and writes 13.56 MHz cards on Android; in System Settings the NFC
switch is on, with nothing below it.

On the phone:
- The controller: an NXP SN220 (the HAL: "processChipType Product : SN220", firmware
  `sn220u.bin`; NCI 2.0, manufacturer 0x04), `/dev/nq-nci`, behind NXP's AIDL HAL
  `android.hardware.nfc-service.nxp` (`android.hardware.nfc.INfc/default`).
- `nfcd` 1.2.6 with `nfcd-binder-plugin` 1.2.1 (AIDL backend), `libncicore` 1.1.32,
  `libnciplugin` 1.2.2 and the repowerd plugin. Its adapter `/nfc0`: enabled, but not powered,
  mode 0.

Verbose `nfcd` (`-vvv`, the service stopped): the HAL opens (`OPEN_CPLT`), CORE_RESET and
CORE_INIT work, then `RF_DISCOVER_CMD` (ActivePollA, PassivePollA, PassivePollB) is answered
with status 1 (STATUS_REJECTED), and the NCI state machine stays in ERROR. Two causes:
- The binder plugin calls the HAL's `coreInitialized` and `prediscover` (NXP's HAL sends its
  configuration to the controller from `coreInitialized`) only when the NCI state machine rests
  in RFST_IDLE (current and next state IDLE). It reported the adapter powered at `OPEN_CPLT`
  already, and `libnciplugin` then turns the start up mode request (reader mode) into
  `nci_core_set_state(RFST_DISCOVERY)` while the state machine is still initializing, so it
  never rests in IDLE and the HAL never got `coreInitialized`. Patched
  (`tools/nfcd-binder-plugin/nfcd-binder-plugin-0001-Report-power-on-after-coreInitialized-and-prediscover.patch`):
  the power-on is reported after the first prediscover. Then: `POST_INIT_CPLT`,
  "CORE_INITIALIZED ok", "PREDISCOVER failed (that's ok)", but the discovery still rejected.
- The rejection itself: a small NCI client on the HAL (python3-gbinder, the same start up, then
  RF_DISCOVER variants): with `NFC_A_ACTIVE_POLL_MODE` (ActivePollA, PassivePollA, PassivePollB)
  status 1; PassivePollA with PassivePollB, or PassivePollA alone, status 0. The SN220 rejects
  the active poll mode (it is for NFC-DEP, peer to peer, only). `libncicore` adds the active A
  and F poll modes to reader/writer mode as well (`NCI_TECH_A_POLL`), and its `Technologies`
  setting cannot tell passive from active. Patched
  (`tools/libncicore/libncicore-0001-Poll-passively-only-in-reader-writer-mode.patch`): reader/
  writer mode uses the passive A and F poll modes; peer mode keeps the active ones.

Both are built like biometryd (`tools/nfcd-binder-plugin/build.sh`, its `Dockerfile` on top of
tools/biometryd's image; `tools/libncicore/build.sh` with that image), at the packaged versions,
into the overlay: `usr/lib/nfcd/plugins/binder.so` (`face9cd3...`) and
`usr/lib/aarch64-linux-gnu/libncicore.so.1.1.32` (`baa628b0...`; the package's symlinks point
to it).

Live (both bind-mounted): "RF_DISCOVER_RSP ok" (PassivePollA, PassivePollB), the state machine
in RFST_DISCOVERY, `/nfc0` powered, mode 2 (reader/writer). The maintainer held a bank card
(an emulated card) to the back: `nfcd` found it three times, Type 4B, Type 4B and Type 4A,
ISO-DEP ("NDEF Tag Application not found", as expected for a bank card), each gone about a second
later when the card moved ("CORE_INTERFACE_ERROR_NTF (Timeout)", "Target is gone").

Screen off and on: `nfcd`'s repowerd plugin powers NFC with the screen (repowerd's
`DisplayPowerStateChange`; `AlwaysOn` in `/var/lib/nfcd/settings` would keep it on), so after the
test it was off, as intended. Waking the screen showed a bug in the first plugin patch: on a
reopen the NCI state machine was still in RFST_IDLE from the last session, so the plugin called
`coreInitialized` before the new session's CORE_RESET and CORE_INIT; the HAL's configuration
traffic got into the reset ("Invalid response 00/03", answered with NXP's A015 parameter), and
the state machine ended in ERROR (a later power-on from ERROR worked). The patch now restarts
the state machine before marking the adapter powered. Live, three times NFC off and on through
`org.sailfishos.nfc.Settings.SetEnabled` (what the Settings switch calls): powered and mode 2
again each time, three "RF_DISCOVER_RSP ok", no warnings. The rebuilt plugin: `2fe8d7c1...`.

Item 8 status: done. The alert slider, the IR emitter and NFC (reading tags; NFC is powered while
the screen is on). Not tested: writing a tag, NDEF tags (`nfcd`'s handlers open their links),
card emulation.

Image with the NFC fixes: `ubuntu.img` `abf06e2f...`, `userdata-ut.img` `e44057df...` (the plugin
`2fe8d7c1...` and the library `baa628b0...` checked in it); sent over USB, checksum matched. To
check after its reboot: `/nfc0` powered from boot, a card read without the live mounts.

After the reboot into `abf06e2f...`: the plugin and the library are the image's (no live mounts),
no rejected discovery and no invalid response in `nfcd`'s journal; the maintainer read the same
card again. All services active; failed units `apparmor` and `console-setup` only.

## 9. Charging

Goal: the battery percentage, the charging state and the time estimates are right; offline
charging (plugging a charger into a powered-off phone) shows the charger screen instead of
booting the system. Read only: nothing about how the phone charges is configured (SUPERVOOC,
OnePlus's fast charging, stays the vendor's).

What is seen (the maintainer, 2026-11-27): the percentage looks right (100 % to 96 % in 8 hours
unplugged), but the lock screen said "4539 hours, 38 minutes until full".

### Time until full (2026-11-27)

The battery is OPlus's charger driver (`oplus_chg_v2`, the device under
`soc:oplus,mms_gauge`). Its sysfs values, read while charging from the PC at 100 %:

| Attribute | Value | Meaning in the driver (`third_party/kernel/sm8650-modules/.../v2/oplus_chg_gki.c`) |
| --- | --- | --- |
| `capacity` | 100 | the percentage shown on Android (UI SOC, state of charge) |
| `charge_full`, `charge_full_design` | 6415000 | the design capacity, µAh (correct unit) |
| `charge_counter` | 5681000 | the gauge's remaining charge, µAh |
| `charge_now` | 4801 | **the USB input voltage in mV** (10000 while SUPERVOOC runs, 0 on wireless), not a charge |
| `current_now` | -431 | the battery current in **mA**, not µA (negative while charging) |
| `energy_full` | 6207 | the gauge's Qmax in mAh, not µWh |
| `power_now` | 0 | always 0 |

UPower (the daemon that Lomiri's lock screen, the battery indicator and Settings read) takes
the kernel's standard units: `energy_full` below 0.01 Wh makes it use charge units, so it saw
6.415 Ah full, 0.0048 Ah now and a 0.43 mA current. That is 28.47 Wh full, 0.02 Wh stored and
about 2 mW of charging: hundreds or thousands of hours until full (634 days at the moment of
reading; the maintainer's 4539 hours at a higher current). The percentage was right because
UPower takes it from `capacity` directly. The lock screen text is Lomiri's `CoverPage.qml`,
from UPower's display device (`BatteryMonitor.timeToFull`). Stone never had this addressed.

The values can only be corrected inside UPower, which reads sysfs itself. Fix:
- **`tools/upower/`**: UPower at the packaged version (1.90.3; Ubuntu's 1.90.3-1 carries no
  patches), plus `upower-0001-Let-udev-properties-declare-odd-charge_now-and-current_now.patch`:
  two udev properties on a battery device:
  - `UPOWER_BATTERY_IGNORE_CHARGE_NOW=1`: `charge_now` is not used, so UPower infers the stored
    charge from the percentage (its existing fallback), which keeps the estimate in step with
    the percentage shown. `charge_counter` would be the physical charge, but at UI 100 % it
    still says 89 %, so "until full" would show hours at 100 %.
  - `UPOWER_BATTERY_CURRENT_NOW_SCALE=1000`: `current_now` times 1000 is in µA.
  Cross-built in Docker on tools/biometryd's image with meson, with Ubuntu's paths and
  hardening flags; only `upowerd` is built (same libraries as the packaged one). Into the
  overlay: `usr/libexec/upowerd` (`20c2e8c9...`).
- **`usr/lib/udev/rules.d/60-giuliac-battery.rules`**: sets both properties on `battery` under
  `soc:oplus,mms_gauge`.

Live (the binary bind-mounted over `/usr/libexec/upowerd`, the rule in `/run/udev/rules.d`,
udev retriggered, UPower restarted): both properties on the device; the battery 28.52 Wh of
28.52 Wh, 1.65 W (405 mA), state `fully-charged` (the driver had changed to `Full` by then), so
the lock screen shows "Fully charged". The "until full" text needs a charge below 100 %.

### Offline charging (2026-11-27)

What is seen, before any test:
- UT's charger mode is `lxc-android-config`'s generator
  (`lxc-android-config-charger-generator`): on a charger boot it makes `charger.target` the
  default target (the Android container, whose init runs the charger screen, and usb-moded; no
  Lomiri). Stone's offline charging works this way (stone's `roadmap-release.md`, item 2).
- The generator finds a charger boot by `androidboot.mode=*charger*` on the kernel command line,
  or by `androidboot.bootreason = "usb"` in `/proc/bootconfig` (MediaTek's). This phone's
  bootloader passes `androidboot.mode` in `/proc/bootconfig` (`androidboot.mode = "normal"`
  now), and on the command line only `oplusboot.mode=normal`. So a charger boot most likely
  starts all of Ubuntu Touch.
- The Android side has what charger mode needs: `/system/bin/charger`, `on charger` sections
  (one in Halium's `init.halium.rc`), and the QTI health service in the charger class.
- The kernel's command line, with `oplusboot.mode`, is in the persistent journal for every boot,
  so a test boot can be identified afterwards.
- giuliac already carries stone's two fixes for the boot after a charger boot (adbd's FunctionFS
  wait, usb-moded's rescue mode off).

First test (2026-11-27): the maintainer powered off with the cable to the PC. No charger screen;
the phone came back up by itself into a normal boot (`oplusboot.mode=normal`,
`androidboot.mode = "normal"`), with no boot in between. A first reading of the journal said
the boot had ended in a reboot ("The system will reboot now!"). That was wrong: every boot starts
at the same clock time before time sync (02:42:34), so `journalctl -b -1` picked an older boot.
Boots are now read by boot ID (`_BOOT_ID=`).

Second test (2026-11-27), with a temporary `dbus-monitor` unit on logind's manager
(`giuliac-test-login1`, gone at reboot): Lomiri called `PowerOff` (its Power off button, after a
250 ms fade-out, `Shell.qml`), logind said "The system will power off now!". Again a normal boot
by itself.

The PMIC's power-on log (`pmic_pon_log`, the last five power events, oldest first; each boot's
copy is the previous one shifted by one) shows what happened after both power-offs:
"Reset Trigger: PS_HOLD, Reset Type: SHUTDOWN, PON Trigger: USB_CHARGER". The phone did power
off, and the PMIC switched it on again because a charger was present: the usual start of a
charger boot. Earlier entries are reboots ("HARD_RESET").

So the bootloader decided to boot normally (it sets `oplusboot.mode` and `androidboot.mode`;
in a charger boot both say `charger`, which OPlus's `boot_mode` module and the charger driver
read). UT's charger generator never came into it. What is known about that decision:
- Android powers off the same way: AOSP's init has no charger logic at power-off
  (`init/reboot.cpp`, `reboot_utils.cpp`: `reboot(RB_POWER_OFF)`).
- Qualcomm's reference bootloader (ABL) boots into charger mode on a charger power-on without
  power key or warm reset, if a "charger screen" flag in the `devinfo` partition is set
  (`fastboot oem enable-charger-screen`). This phone's `devinfo` (4 KiB) is all zeros, so
  OnePlus's bootloader keeps its settings elsewhere.
- The bootloader passes no `oplusboot.startupmode` (OPlus's power-on reason; "parse poweron
  reason i = 0") and no `oplus_charger_present`.
- Stone's bootloader (an older OnePlus) does boot into charger mode with `force_normal_boot=1`.

Third test (2026-11-27): the cable plugged into the phone after it was off. It booted the system
again; the PMIC log's new entry is again "SHUTDOWN, PON Trigger: USB_CHARGER", and the boot has
`oplusboot.mode=normal`. The maintainer found that this is the phone's own behavior: on ColorOS
and OxygenOS too, a charger plugged into the powered-off phone (or present at power-off) starts
the system, with no charger screen. So there is no offline charging mode to support; the
bootloader never asks for one. **Offline charging: skipped** (vendor behavior). The charger
generator's missing `/proc/bootconfig` case does not matter on this phone for the same reason.

Item 9 status: done. Battery percentage and charging state were already right; the time
estimates are fixed (rebuilt `upowerd` and the udev rule, live only so far); offline charging
does not exist on this phone.

Image with the UPower fix: `ubuntu.img` `4362d9b4...`, `userdata-ut.img` `1430911c...` (`upowerd`
`20c2e8c9...` and the rule checked in it); sent over USB, checksum matched. To check after its
reboot: the battery's udev properties, UPower's energy and rate, the lock screen's estimate.

## 10. Power and AppArmor

Scope (the maintainer, 2026-11-27): deep sleep is proven to work; thermal profiles move to the
performance stage (stage 3). What is left here is AppArmor.

Correction (2026-11-27, item 11): the phone had never suspended. `suspend_stats` showed 0
successes on every boot; the overnight drop (100 % to 96 % in 8 hours) was the CPUs' idle
states with the system awake. Item 11 makes it suspend.

### AppArmor (2026-11-27)

Goal: `apparmor.service` loads the system profiles; confined services and apps work, with D-Bus
mediation as on UBports' supported devices (the feature matrix's `apparmorPatches`).

What is seen:
- The kernel (6.1 Halium) has AppArmor with Ubuntu's mediation: LSMs `capability,safesetid,
  apparmor`; `features/dbus` (mask `acquire send receive`, which tells dbus-daemon to mediate),
  `network/af_unix`, `domain/stack`; `SO_PEERSEC` on both bus sockets gives a label
  (`unconfined`, dbus-daemon's). So nothing is needed in the kernel (stone needed four backported
  patches for this).
- `apparmor.service` fails at every boot. lxc-android-config's drop-in runs
  `wipe-aa-cache-on-channel-switch.py` as `ExecStartPre`; on a rootfs not installed by
  system-image (no channel in `/etc/system-image/config.d`) it logs "Current system is not
  system-image based. Skip all processing" and returns 1, so the profiles never load. Stone had
  the same failure (`stone-no-system-image.conf`).
- Loaded anyway: 24 profiles, the click apps' (the app launcher loads them) and `snap-confine`.
  Not loaded: the 125 files in `/etc/apparmor.d`, among them telepathy (Mission Control,
  telepathy-ofono), media-hub, mediascanner, Messaging, Morph and the download manager's
  extractor. Those services ran unconfined.
- The Android container stays unconfined: `/var/lib/lxc/android/config` sets
  `lxc.apparmor.profile = unconfined` (checked before loading `lxc-start`'s profile).

Fix: **`usr/lib/systemd/system/apparmor.service.d/zz-giuliac-no-system-image.conf`**, read after
lxc-android-config's drop-in: `ExecStartPre=` cleared and set again with `-`, so the script's
failure is ignored.

Live (the same drop-in in `/run/systemd/system/apparmor.service.d/`, `daemon-reload`, restart):
"Reloading AppArmor profiles", the service active after about 1 s, 162 profiles loaded. Restarted
under their profiles: media-hub (`/usr/bin/media-hub-server (enforce)`), mediascanner, Mission
Control (user services), and telepathy-ofono (stopped; Mission Control started it again,
`(enforce)`, SIM 1 registered on Fizz again). Denials since the load: media-hub's two
`Introspect` calls (`com.lomiri.Repowerd`, `com.canonical.Unity.Screen`) and its reads of
`trace_marker` and its own `environ`; the same as stone's, harmless.

The maintainer's test with those services confined (2026-11-27): Music, a ringtone preview,
video in Gallery, a call, an SMS, Morph with a link; everything works. 49 denials in all, the
classes stone recorded:
- file opens by confined apps (Music, Gallery, Messaging, Morph): `trace_marker`, CPU sysfs
  (`present`, `cpu_capacity`, `cpuinfo_max_freq`), the GPU's `gpu_model`, the Qt shader cache,
  `/etc/ubuntu-touch-session.d/android.conf`, `/usr/local/lib/python3.12/dist-packages/`,
  `/proc/<pid>/environ`, `loginuid`;
- D-Bus: apps calling `com.lomiri.libertine.Service.Operations.list`, which no app policy allows
  (by design), and media-hub's two `Introspect` calls;
- new compared with stone: media-hub opening `/dev/binderfs/features/extended_error` (libgbinder's
  probe of an optional binder feature); playback works.

Item 10 status: done. AppArmor loads the system profiles, with D-Bus and socket mediation; deep
sleep works; thermal profiles in stage 3.

Image with the AppArmor drop-in: `ubuntu.img` `da78314c...`, `userdata-ut.img` `8da163e2...` (the
drop-in and `upowerd` `20c2e8c9...` checked in it); sent over USB. To check after its reboot:
`apparmor.service` active, about 162 profiles, the confined services labelled from boot.

## Before stage 3: debugging turned down (2026-11-27)

The maintainer: before the performance stage, turn off or turn down the debugging features, so
that the measurements are more accurate. Inventory (phone idle, screen on, 3 minutes after boot):

| Item | Where it comes from | Cost | Done |
| --- | --- | --- | --- |
| Kernel messages in the journal (`ReadKMsg=yes`; `SystemMaxUse=2G`, `SystemMaxFileSize=128M`) | `overlay-devel/.../journald.conf.d/zz-giuliac-bringup.conf` (item 3's boot log loss) | about 400 journal lines a minute, nearly all from the kernel log: vendor drivers (OPLUS charger dumps every 5 s, the display's status check, Wi-Fi wake events) and the Android container's init and servicemanager, which log through it | file removed: UT's defaults (`ReadKMsg=no`, 500 MB, lxc-android-config) |
| usb-moded's debug log (`-D`) | `overlay-devel/.../usb-moded.d/zz-giuliac-devel.conf` | quiet at idle, chatty at USB events | file removed |
| The QHDC loop: the GNSS HAL (`android.hardware.gnss-aidl-service-qti`, through `libizat_core.so`) asks for `vendor.qti.qhcp.IQHDC/default` about once a second; no such service exists in the container, so servicemanager asks init to start it, which fails | the vendor's location stack (QHDC is Qualcomm's consent based data collection); no switch in `izat.conf` or `gps.conf` | three wake-ups a second (init, servicemanager, the HAL) and 180 kernel log lines a minute, all day | not a debug feature: stage 3 (wake-ups) |
| Kernel debug options (`KASAN`, `UBSAN`, `SLUB_DEBUG`, `PAGE_OWNER`, `FTRACE`, `SCHED_DEBUG`, `INIT_ON_ALLOC_DEFAULT_ON`) | GKI and the vendor's fragments; `kernel/halium-giuliac.config` adds none; the costly ones are off from the vendor's command line (`kasan=off`, `slub_debug=-`, no `page_owner`); tracing off | small | unchanged (the vendor's kernel configuration) |
| crDroid `userdebug` (`ro.debuggable=1`), Perfetto's `traced` idle, logd | crDroid | small | unchanged |
| adb without authorization, ssh over USB, the USB development mode, sudo | `overlay-devel` | nothing at idle | kept: the measurements need them |

No debug feature showed up as CPU load (`top` over 10 s: 94.7 % idle; journald 0.2 %). The one
large consumer is the display's `crtc_event` kernel thread (22.6 % of a core with the screen on),
a stage 3 subject.

Live (a `/run/systemd/journald.conf.d/zzz-giuliac-test.conf` with `ReadKMsg=no` and
`SystemMaxUse=500M`, journald restarted): 4 journal lines in 60 s, 2 of them the check's own
`sudo`.

What this gives up: the kernel log and the Android container's log of earlier boots (the PMIC
power-on log, the command line) are no longer kept; the current boot's are in `dmesg` (256 KiB,
about 10 minutes at the vendor drivers' rate). For a debugging session, kernel messages go back
into the journal until the next reboot with:

```
sudo mkdir -p /run/systemd/journald.conf.d
printf '[Journal]\nReadKMsg=yes\n' | sudo tee /run/systemd/journald.conf.d/zzz-giuliac-kmsg.conf
sudo systemctl restart systemd-journald
```

The NOTICE row of the Pixel 6a port's files no longer lists `zz-giuliac-bringup.conf`.

Image: `ubuntu.img` `0d0b5222...`, `userdata-ut.img` `4f5e03d1...` (`/etc/systemd/journald.conf.d/`
holds only `lxc-android-config.conf`, `/etc/default/usb-moded.d/` only `device-specific-config.conf`
and `giuliac.conf`); sent over USB. To check after its reboot: journald without kernel messages,
usb-moded without `-D`, adb and ssh as before.

## 11. Wi-Fi with the screen off, and suspend (2026-11-27)

The maintainer: Wi-Fi drops with the screen off. Suspend (here: suspend to RAM, the kernel's
"deep sleep", with userspace frozen) turned out to be the same subject, and it had never
succeeded: `/sys/kernel/debug/suspend_stats` showed `success: 0` on every boot, the failures
counting up. Three things stopped it, one behind the other.

How it was measured: a logger on the PC (the phone unplugged, the screen off) sent nothing for
6 minutes, then a ping and an ssh connection every 2 s for 2 minutes. On the phone, the time
spent suspended is `CLOCK_BOOTTIME` minus `CLOCK_MONOTONIC` (the second stops during suspend),
and the reasons are the kernel's `Pending Wakeup Sources` lines (the kernel log back in the
journal for the session, a `/run` drop-in). Journal timestamps cannot measure it: journald stamps
kernel lines when it reads them, after the resume.

### 1. Bluetooth's suspend preparation

At every suspend attempt the Bluetooth core's PM notifier prepares the controller with HCI
commands (scanning off, wake filters). Behind `hci_vhci` the controller is the Android HAL's
(bluebinder), so the commands go over the chip's UART, and the UART driver's wakeup source
(`898000.qcom,qup_uart`) was pending each time: the attempt aborted. Android sends nothing at
suspend; its HAL puts the UART to sleep itself.

Fix: `kernel/vhci/0002-Bluetooth-hci_vhci-leave-the-controller-alone-at-suspend.patch`, a module
parameter `no_suspend_notifier` (default on) that sets the core's
`HCI_QUIRK_NO_SUSPEND_NOTIFIER`. `tools/build-rootfs.sh` applies every `kernel/vhci/*.patch`.

Live (the patched module loaded by hand, bluebinder restarted): suspends now reached the freeze,
and failed there on the next two causes.

### 2. Wi-Fi: no Wake-on-WLAN trigger

With no Wake-on-WLAN (WoWLAN) trigger set, the kernel's cfg80211 disconnects Wi-Fi at every
suspend (`reason=3`, locally generated): this is the drop with the screen off. The wpa_supplicant
log showed it at 14:10:02 and 14:13:01 in a quiet run. The phy supports every trigger
(`iw phy`); the vendor's `wpa_supplicant_overlay.conf` sets `wowlan_triggers=magic_pkt`, but on
UT NetworkManager starts wpa_supplicant without a configuration file, and NetworkManager's own
setting, `wifi.wake-on-wlan`, was at its default (`0x1`, leave it alone), so nothing set one.

The disconnect also blocked suspend: removing the access point's peer frees qcacld's per-peer
`peer_set_key` wakeup source (`components/mlme/core/src/wlan_mlme_main.c`), which sends a uevent
while userspace freezes. The health HAL (`android.hardware.health-service.qti`) waits on the uevent
socket with `EPOLLWAKEUP`, so the `NETLINK` wakeup source aborts the freeze.

Fix: `overlay/system/usr/lib/NetworkManager/conf.d/zz-giuliac-wake-on-wlan.conf`, a global default
`wifi.wake-on-wlan=8` (the magic packet, the vendor's trigger) for connections that leave it at
the default. With a trigger set, cfg80211 keeps the link and the Wi-Fi chip wakes the phone for
traffic to it (qcacld's own wake patterns, ARP and unicast).

### 3. Bluetooth's background scan without a filter

BlueZ keeps a passive LE scan running for paired devices that reconnect by themselves (the
keyboard). The kernel normally lets the controller filter it to those devices (the accept list),
but it cannot put a device that gave an IRK (an identity resolving key, for private addresses)
there unless LL privacy is on (the controller resolving private addresses itself), and in kernel
6.1 that is an experimental feature, off by default (`net/bluetooth/hci_sync.c`,
`hci_le_add_accept_list_sync`). The keyboard gave one (`identity_resolving_keys` in debugfs), so
the scan took every advertisement nearby, about 19 a second (other people's phones and laptops),
each one over the UART: `898000.qcom,qup_uart` pending again.

The controller supports LL privacy (LE feature bit 6; a 32-entry resolving list), and the kernel
offers it to BlueZ (`15c0a148-c273-11ea-b3de-0242ac130004`, "LL privacy").

Fix: `patches/bluez/0001-main.conf-LL-privacy-for-the-background-scan.patch`, BlueZ's
`KernelExperimental` set to that UUID in `/etc/bluetooth/main.conf` (BlueZ reads no other main
configuration), applied by `tools/build-rootfs.sh` to the root filesystem's copy, no fuzz.

### Live results

| Run | Setup | Suspends (success / failed) | Asleep | Reachable | Wi-Fi drops |
| --- | --- | --- | --- | --- | --- |
| Before | stock | 0 / counting up | about 1.5 s of the boot | yes (the phone never slept) | at each attempt |
| Patched vhci | 1 | 0 / +16 in two runs (`NETLINK`, `qup_uart`) | none | 55 of 57 probes | yes |
| WoWLAN, Bluetooth off | 1, 2 | 80 / +20 | 352 s in 8 minutes | 52 of 52 probes (ping and ssh) | none |
| LL privacy, Bluetooth on | 1, 2, 3 | +52 / +6 | 442 s in 8.5 minutes | yes (ssh) | none |
| Image `dc15fe30...`, Bluetooth on | 1, 2, 3 from boot | 121 / 15 | 291 s in 8 minutes | 54 of 54 probes (ping and ssh) | none |

The failures that remain are real wake events, which a suspend attempt is meant to give way to:
messages from the modem over QRTR (`qcom_rx_wakelock`, the most), RTC alarms, the battery gauge,
and once each `NETLINK` and the Wi-Fi chip (`cnss_pci`, `-11` at noirq). With LL privacy, the
accept list and the resolving list hold the keyboard, and `btmon` saw 0 advertising reports in
60 s.

Image: `ubuntu.img` `dc15fe30...`, `userdata-ut.img` `977e06ab...` (the three fixes checked inside
it), to be sent over USB. To check after its reboot:
`iw phy phy0 wowlan show` (magic packet), `btmgmt` showing LL privacy on, the keyboard and the
earbuds reconnecting, then the quiet run again.

Result (2026-11-27): all three active from boot; the quiet run in the table above; the
keyboard, asleep after it, reconnected at a keypress (the maintainer). Item 11 done.

## 12. GNSS: the QHDC wait (2026-11-27)

The loop (found before stage 3, see the inventory above): about once a second the GNSS HAL asks
servicemanager for `vendor.qti.qhcp.IQHDC/default`, servicemanager asks init to start it, init
cannot. Three wake-ups a second and three log lines, all day while the phone is awake.

Who waits: `izat_manager::Lcs` in `libizat_core.so` (log tag `IzatSvc_lcs`, Qualcomm's location
crowdsourcing), created by `IzatApiV02`'s timer callback after a feature status query whose
answer is not looked at, so on every boot. Its `qhdc_open` calls `AServiceManager_waitForService`,
which never gives up: libbinder retries once a second and logs "Waited one second for ...".

Who should answer: `/vendor/bin/qms` (`vendor.qms`, Qualcomm's QMS, `qms.rc`), which registers
`IQHDC`, `ITxPwrService` and `IQEPI` (all `vendor_hal_qms_service` in the vendor's service
contexts). Here it registers none. `debuggerd -b` (thread stacks, the process left running):
`Qms::start()` waits for an acknowledgement from its two child processes, `qsap_qms_1` and
`qsap_qms_2`; both are stuck in `exit()`. A child switches to its own SELinux domain
(`setcon("u:r:vendor_qms_1:s0")`, `..._2`) before it executes `qms` again in child mode; on
UT the kernel runs AppArmor and no SELinux (`/sys/kernel/security/lsm`: capability, safesetid,
apparmor; `getenforce`: Disabled), so `setcon` fails, the child calls `exit(-1)`, and `exit`
hangs in QMS's logger's destructor, joining a thread that exists only in the parent. The
parent waits for ever, so `IQHDC` never appears. QMS logs to its own files, not logcat
(`/data/vendor/qms_logs`, empty).

What QMS does besides `IQHDC` (from its strings): data collection campaigns with consent levels
and HTTP uploads (QDDP), transmit power control (SmartTx, `ITxPwrService`), Wi-Fi and Bluetooth
coexistence (it talks to wpa_supplicant and hostapd).

Decision (the maintainer, 2026-11-27): run QMS as on stock, so that it registers `IQHDC`, rather
than a stand-in service or leaving the loop.

Fix: `tools/stubs/nosetcon.c`, a `setcon()` that reports success (no SELinux domain exists to
switch to; the container runs unconfined under AppArmor), built by `tools/build-rootfs.sh` into
`/odm/lib64/libgiuliac-nosetcon.so` through the Halium overlay (the vendor linker namespace
takes libraries only from `/odm` and `/vendor`), and
`overlay/system/usr/share/halium-overlay/vendor/etc/init/qms.rc`, the vendor's with one line
added, `setenv LD_PRELOAD /odm/lib64/libgiuliac-nosetcon.so`. The children get no environment
(QMS executes them with an empty one), and need none: the parent calls `setcon` between fork
and exec.

Live (the library through a temporary overlay over `/odm/lib64`, `vendor.qms` stopped, `qms`
started by hand as radio with the preload): both children start (`qsap_qms_1`, `qsap_qms_2`),
`IQHDC` and `ITxPwrService` registered (`IQEPI` not), the last lookup 2 s before QMS came up and
none after, the GNSS HAL running on. QMS opened no internet socket (only unix and netlink ones),
used 0.2 s of CPU in its first minute, and wrote small encoded state files in
`/data/vendor/qms/qhcp`; Wi-Fi unchanged (5765 MHz, 1200 Mbit/s). To watch: QMS's network use
over a longer run.

Image: `ubuntu.img` `45e33d95...`, `userdata-ut.img` `fae6220e...` (the library and `qms.rc` checked
inside it), sent over USB. To check after its reboot: `vendor.qms` running with both children,
`IQHDC` registered, no lookups, QMS's sockets.

After its reboot (2026-11-27): `vendor.qms` started by init with both children, `IQHDC` and
`ITxPwrService` registered, no lookup in the kernel log since boot; QMS without an internet
socket, 0.06 s of CPU in its first 40 s; Wi-Fi as before; the GNSS HAL running. To check: a GNSS
fix outdoors, and QMS's network use over a longer run.

After 22 minutes (2026-11-27): no internet socket from QMS or its children at the check (a
point in time: a short connection between checks would not show), 0.47 s of CPU in all.

## 13. Display: the crtc_event thread (2026-11-27)

The display's `crtc_event:199` kernel thread (the event worker of the panel's CRTC, the
display pipeline) used 22 to 27 % of a core with the screen on, even on a still screen, and woke
about 1,500 times a second.

Cause, from its kernel stack sampled 400 times: almost every sample in `vblank_ctrl_worker` →
`sde_crtc_vblank` → a runtime resume or suspend of the display subsystem (MDSS):
`msm_dss_enable_vreg` (regulators), `msm_dss_enable_clk` (clocks, PLL), bus bandwidth votes,
`sde_rsc` (Qualcomm's display power-state controller), `sde_vbif_axi_halt_request`, each a round
trip to the power controller over RPMh. A trace of the DRM events (2 s): the vendor composer's
`SDM_EventThread` queues a vblank event on every frame (104 a second); with DRM's
`vblankoffdelay` at -1 (switch off as soon as nobody waits), the vblank interrupt was switched
off after each event and on again for the next, and with this command mode panel
(`1264x2780x120cmd`) each switch powers the display hardware down or up.

Why every frame: Mir's Android platform (`mir-android2-platform`,
`hwc_blanking_control.cpp`) turns HWC vsync on when the display turns on and off only when it
turns off; Mir uses the vsync timestamps to pace its clients. Android's SurfaceFlinger turns
hardware vsync off when nothing draws.

Live, the parameter set by hand for 10 s each: stock 22.4 % and 1,403 switches a second; 0 (keep
vblank on): 0.4 % and 119 (one per frame); back to stock 24.2 %.

Battery (the maintainer: unplugged, the screen on and still, automatic brightness off; a script
on the phone, `/run/giuliac-vblank-power.py`, alternated the two values every 2 minutes, holding
the screen on through repowerd, and put the stock value back):

| Phase | Current, mean (median) | Power | `crtc_event` |
| --- | --- | --- | --- |
| stock | 111 mA (102) | 497 mW | 27.1 % |
| vblank on | 104 mA (100) | 464 mW | 0.1 % |
| stock | 109 mA (104) | 487 mW | 27.2 % |
| vblank on | 107 mA (101) | 476 mW | 0.1 % |

Brightness 899 throughout. Keeping the display hardware powered between frames costs less than
switching it off and on 120 times a second.

First fix (replaced, see below): `overlay/system/usr/lib/tmpfiles.d/giuliac-vblank.conf`,
`vblankoffdelay` 0 at boot (`drm` is built into the kernel, so the parameter exists before
`systemd-tmpfiles-setup`, at 2.65 s). With the screen off the CRTC is disabled and the vblank interrupt with it.
Not done: Mir turning HWC vsync off when nothing draws, as Android does (a Mir change; it
would save the per-frame vblank interrupt on a still screen too).

Image: `ubuntu.img` `5d3faa59...`, `userdata-ut.img` `e3e401d5...` (the tmpfiles line checked
inside it, item 12's `qms.rc` still there), sent over USB. To check after its reboot:
`vblankoffdelay` 0, `crtc_event` near 0 % with the screen on.

After its reboot (2026-11-27): `vblankoffdelay` was -1 again. `systemd-tmpfiles` had written 0
(no error), but the vendor sets the value itself: `/vendor/bin/init.qcom.early_boot.sh`, run by
Android init at early boot in the container, writes -1, after the tmpfiles line. So -1 is the
vendor's value, chosen for Android, whose compositor turns vsync off when nothing draws.

Decision (the maintainer, 2026-11-27): override it with 0, a deliberate exception to keeping the
vendor's values, on the measurement above.

Fix, replacing the tmpfiles line (removed):
`overlay/system/usr/share/halium-overlay/vendor/bin/init.qcom.early_boot.sh`, the vendor's
script with a comment and that one value changed (`echo 0`), bind-mounted over the original
by the Halium overlay at container start, as `vndservicemanager` is.

Image: `ubuntu.img` `272d69a0...`, `userdata-ut.img` `1ad19f90...` (the script checked inside it,
identical to the repository's, mode 755; no tmpfiles line), sent over USB. To check after its
reboot: `vblankoffdelay` 0, `crtc_event` near 0 % with the screen on.

After its reboot (2026-11-27): the script bind-mounted over the vendor's, `vblankoffdelay` 0 from
boot; `crtc_event` 0.8 % of a core and 118 wake-ups a second (one per frame) with the screen on,
against 22 to 27 % and about 1,500 before; items 11 and 12 as before (Wake-on-WLAN, Bluetooth,
QMS with no QHDC lookups). Item 13 done.

After the reboot into `0d0b5222...`: journald with lxc-android-config's `ReadKMsg=no` and
`SystemMaxUse=500M` (no other drop-ins), no kernel lines in this boot's journal; usb-moded runs
`--systemd --force-syslog -f`; adb, ssh, AppArmor (162 profiles) and all services active; SIM 1
registered. At 3 minutes of uptime the journal took 3 lines in 60 s, all from the check itself.
Failed units: `console-setup` only.

## 14. The Bluetooth toggle (2026-11-27)

The maintainer: turning Bluetooth off in System Settings does nothing; back on the Bluetooth page the
toggle is on again, and the earbuds stay connected. (stone had a toggle that did not disconnect
cleanly: `stone-ut/docs/roadmap-release.md` item 13.)

What is seen:
- `bluetoothctl power off` works and stays off (BlueZ's own power off; `bt-autoconnect` logs "powered
  off"). So the toggle takes another way.
- System Settings' toggle is `ayatana-indicator-bluetooth`'s `bluetooth-enabled` action. The
  indicator's log: "Can't open /dev/rfkill for use as a killswitch backend: Permission denied" at
  start (item 2's udev rules, as intended), then **"Could not write rfkill event: Bad file
  descriptor" at every toggle** (20:26, 20:28 twice, 21:00).
- The cause is the indicator's own (upstream 26.6.1, `src/bluez.vala`): its killswitch field is
  initialised with `new RfKillSwitch ()`, so it is never null, even when that killswitch could not
  open `/dev/rfkill` (`is_valid()` false); `main.vala` creates the backend with `new Bluez (null)`,
  and `try_set_enabled()` only falls back to `org.bluez.Adapter1.Powered` when there is no
  killswitch. So with `/dev/rfkill` not writable the toggle can never work. Item 2's live test set
  `Powered` with `busctl`, not through the indicator, so it missed this.
- stone's case was the other way round: its users could write `/dev/rfkill`, so its toggle blocked
  rfkill, and the kernel closed `hci0` without an HCI Disconnect (stone's kernel patch 0010). Kernel
  6.1 does the same (`hci_rfkill_set_block()` → `hci_dev_do_close()` → `hci_dev_close_sync()`: the
  links dropped on the host side only, `hci_conn_hash_flush()`), and here a block also cuts the chip
  (`bt_power`). BlueZ's `Powered = false` is the clean way: a mgmt power off disconnects every link
  first, and the chip and the HAL stay up.

Choice (the maintainer): fix the indicator, rather than undo item 2's rules.

Fix:
- `tools/ayatana-indicator-bluetooth/ayatana-indicator-bluetooth-0001-bluez-fall-back-to-BlueZ-s-Powered-when-dev-rfkill-cannot-be-opened.patch`:
  the field starts null; the constructor keeps a killswitch it is given as before, or else its own
  `RfKillSwitch` only if `is_valid()`. With `/dev/rfkill` writable nothing changes; without it the
  toggle sets `Powered`. For upstream.
- `tools/ayatana-indicator-bluetooth/build.sh` (Dockerfile on the cross image): upstream's `26.6.1`
  tag plus the patch, CMake with Vala (native) and the cross compiler, Ubuntu's hardening flags.
  Output `overlay/system/usr/libexec/ayatana-indicator-bluetooth/ayatana-indicator-bluetooth-service`,
  sha256 `c2fbfc2f...`, the same from two builds.
- The installed package is UBports' `26.6.1-1ubports1` (packaging commit `66ea68e`, not public in
  a place found). Against its binary: the same linked libraries, the size within 16 bytes, and
  every `bluez.vala:<line>` message shifted by exactly the patch's 8 lines: UBports' `bluez.vala` is
  upstream's.

Live (2026-11-27; the binary bind-mounted from a tmpfs, the indicator restarted):
- Through the indicator's action (`org.gtk.Actions.SetState bluetooth-enabled`): off and on, BlueZ's
  `Powered` followed, it stayed off, the action's state followed; no rfkill warning.
- The maintainer, System Settings, the earbuds connected: they disconnected, the toggle stayed off on
  the page reopened, and they reconnected when Bluetooth went on. Log: 21:14:09 powered off ("were
  connected: Moondrop Nekocake"), 21:14:14 on, connected at 21:14:19 at the first attempt.

Image: `ubuntu.img` `0cd45b37...`, `userdata-ut.img` `acc00c80...` (the service checked inside it, `c2fbfc2f...`,
mode 755). To check after its reboot: the toggle with the earbuds, from the installed binary.

## 15. Bluetooth music too quiet (2026-11-27)

The maintainer: earbuds connected after a boot, music played, no call yet: the volume is "nerfed",
well below what it should be; it may come back after a call. (stone saw the same: "A2DP was quiet at
first (3/4 of the slider was 'acceptable') and normal after a call. Not investigated yet",
`stone-ut/docs/roadmap-hardware-2.md`.)

What is seen (PulseAudio 16.1, the Moondrop Nekocake on A2DP):

| Volume | Value |
| --- | --- |
| the earbuds' sink (`bluez_sink.23_10_19_B3_D1_4C.a2dp_sink`, `HW_VOLUME_CTRL`) | **31 %, -30.1 dB** |
| BlueZ's `MediaTransport1.Volume` for it (0 to 127) | **40** (= 31 %) |
| the music's stream (`media-hub-server`, role `multimedia`: what the slider sets) | 28 %, -33.6 dB |
| the speaker's sink, for comparison | 100 % |

- Ubuntu Touch's volume slider sets the per-role stream volume; every sink is meant to stay at 100 %.
  The earbuds' sink is a hardware volume: `module-bluez5-device` runs with
  `avrcp_absolute_volume=1`, so its volume is the earbuds' own (AVRCP absolute volume), and
  PulseAudio takes it from them when they connect. No `module-device-restore` is loaded, so the 31 %
  came from the earbuds (a volume they remembered). The music was 28 % of 31 %, about 9 %.
- A call sets the earbuds' speaker volume over HFP (`+VGS`, ofono); these earbuds seem to keep one
  volume for calls and music, so A2DP came back at full level after a call.
- Turning absolute volume off would not help: the earbuds would keep their own 40 of 127.

Live test: `pactl set-sink-volume ... 100%`: the transport went to 127, and the maintainer: "Volume is
back to normal, slider steps sound even".

Fix: `overlay/system/usr/libexec/giuliac/bt-volume.py` with `giuliac-bt-volume.service` (user, wanted
by `pulseaudio.service`, as `giuliac-bt-sco-hal`): it watches PulseAudio (`pactl subscribe`) and sets
every bluez sink that appears (and those present at start) to 100 %, which sends 127 to the device;
the slider is then the only volume, as on the speaker. It acts only when a sink appears, so the
device's own buttons still work while it is connected; after a call the A2DP sink is created again
and reset again.

Live (2026-11-27; the helper as a transient user unit from `/run`): the earbuds lowered to 31 %
(transport 39), disconnected and connected again with `bluetoothctl`: the helper logged "volume
100%" for the new sink, the transport read 127, the earbuds connected.

stone has the same issue and the same fix would apply (the same PulseAudio setup).

Image: `ubuntu.img` `b9d3ff7c...`, `userdata-ut.img` `39ffe724...` (checked inside it: `bt-volume.py` 755,
the user unit and its `pulseaudio.service.wants` link; item 14's indicator as before).

After its reboot (2026-11-27): `giuliac-bt-volume` started at 10.4 s and set the earbuds' new sink to 100 %
at 19.7 s ("volume 100%"); the sink at 100 %, the transport at 127; the maintainer: "Volume is normal this
time." **Item 15 done.** (Boot clean: only `console-setup` failed, as at every boot; item 14's indicator
`c2fbfc2f...` and the display service active.)

Item 14 on the installed image (2026-11-27, the maintainer): the Bluetooth toggle works as expected (off
disconnects the earbuds and stays off, on reconnects them). **Item 14 done.**

## 16. Game controllers drop 5 s after they reconnect (2026-11-27)

The maintainer: the same issue as on the Nothing Phone (1) (`spacewar-ut-fixes/bluetooth-controllers`):
a paired game controller works the first time, but once it has disconnected it never connects
properly again: it connects and drops about 5 s later, until it is unpaired and paired again.

The cause found there (with a btmon trace, that is BlueZ's HCI packet logger) is a kernel race, and
this kernel has it too:

1. The controller reconnects to the phone; the link is encrypted with the stored link key
   (Encryption Change).
2. The kernel sends HCI Read Encryption Key Size, to check the key's length, and until the answer
   `conn->enc_key_size` is 0.
3. Within milliseconds the controller opens its HID channels (L2CAP Connection Request, PSM 17).
   `l2cap_connect()` checks the encryption key size of incoming connections
   (`net/bluetooth/l2cap_core.c` line 4194, `l2cap_check_enc_key_size()`), sees 0 and answers
   "security block"; the controller gives up and disconnects.
4. A first pairing works because the phone opens the channels itself then, and outgoing channels
   wait for the key size.

Upstream fixed it in c82b6357a546 ("Bluetooth: hci_event: Fix not using key encryption size when
its known"): while the read is pending, the key size stored with the link key (or LTK) is used, or
the minimum allowed size if none is stored; the answer is checked for a downgrade and stored. This
kernel (android16-6.1, the stock `net/bluetooth`) has the strict check but not the fix:
`hci_encrypt_change_evt()` and `hci_conn_complete_evt()` send the read without setting the size.

Where the code is: unlike spacewar's (built into the kernel), the Bluetooth core here is a GKI module,
`/system_dlkm/lib/modules/android16-6.1/bluetooth.ko`, loaded by the vendor's
`system_dlkm_modprobe.sh` in the Android container at early init; the stock `hidp`, `rfcomm`,
`hci_uart`, `btqca`, `btbcm`, `btsdio` and our `hci_vhci` depend on it. The stock module has the same
`srcversion` (AC5B32401A8895B729DB275, a checksum of its sources) as the one our kernel build makes
from `third_party/kernel/sm8650`, so the source is the stock one. So only this one module is
replaced; the kernel and boot image stay as they are.

Fix:

- `kernel/bluetooth/0001-Bluetooth-hci_event-Fix-not-using-key-encryption-size-when-its-known.patch`:
  upstream's commit backported to 6.1 (spacewar's patch is the 6.6 backport). Upstream adds
  `hci_conn_key_enc_size()` to `hci_conn.c` and `hci_core.h`; here it is a static function in
  `hci_event.c`, so no header changes and the module's exported interface stays the stock one.
  `hci_read_enc_key_size()` sets `conn->enc_key_size` before it sends the read, both callers use it,
  and `hci_cc_read_enc_key_size()` checks for a downgrade and stores the size.
- `tools/build-rootfs.sh` builds `bluetooth.ko` with it as an external module against `out/kernel`, as
  `hci_vhci.ko` (so the kernel tree stays clean), and puts it, debug info stripped, at
  `/usr/share/halium-overlay/android/system_dlkm/lib/modules/android16-6.1/bluetooth.ko`.
  `mount-halium-overlay` bind-mounts it over the stock file; `/android/system_dlkm` and the
  container's `rootfs/system_dlkm` are in the same shared mount group (as `/android/vendor` and the
  container's `/vendor`, where `qms.rc` and `init.qcom.early_boot.sh` already arrive this way), and the
  overlay is mounted before the container starts.
- The other modules are bound to `bluetooth.ko` by symbol checksums (modversions: a CRC of each
  exported function's signature). The build stops unless all 78 of the new module's checksums equal
  the kernel build's `Module.symvers` ones; checked against the stock module too: the same 78 values.
  `vermagic` is ours (`6.1.175-halium-g401c752bf56d`, as the running kernel). The kernel does not
  require signed modules, as for `hci_vhci.ko`.

Image: `ubuntu.img` `85b43e63...`, `userdata-ut.img` `be87d733...` (the module 1,215,360 bytes; the
stock one is 1,215,425).

After its reboot (2026-11-27): the overlay's `bluetooth.ko` is bound over both
`/android/system_dlkm/...` and the container's `rootfs/system_dlkm/...`, and the loaded module is ours
(`/sys/module/bluetooth/srcversion` 9A4AE931B5A4D8F52EA1D40, the stock one is AC5B32401A8895B729DB275);
`hidp`, `rfcomm`, `hci_uart`, `btqca` and `hci_vhci` loaded against it with no checksum or symbol
errors; bluebinder and bluetoothd up. A bonded DualShock 4 (054C:05C4) reconnected at 40.9 s and again
at 54.0 s and stayed connected each time; the maintainer: "Controller connection is reliable now."
**Item 16 done.** (Boot clean: only `console-setup` failed, as at every boot; the HCI Reset timeout at
9.1 s is item 2's, before the vendor's HAL is up.)

## 17. Playback breaks up while the same program records (2026-11-28, UTDeck's port item P10)

Found in UTDeck's stage 6.1 (its `docs/ut-deck/stage6.1-measuring.md`): Need for Speed Most Wanted plays
one stream (Wine, `float32le 2ch 48000Hz`) and records one the whole time (`s16le 1ch 11025Hz`, its voice
chat), and its sound broke up; with `pactl suspend-source source.primary_input 1` it played clean. The
game's playback buffer in PulseAudio fell under 2 ms in 10 of 40 samples. UTDeck does not hide the
microphone from games, so the fix has to be the port's.

Setup: PulseAudio 16.1 with `module-droid-card-30` (`pulseaudio-modules-droid-30` 14.2.109) on the
vendor's audio HAL (`android.hardware.audio@7.1`); the sink at `s16le 2ch 48000Hz`, 21 ms; the source
`source.primary_input` at `s16le 2ch 44100Hz` (PulseAudio's default rate) with a 20 ms buffer.

### Where it is lost

Tests without a game, at a low volume (a 440 Hz tone at about -26 dBFS, the system's media volume as
it was):

- `pacat` playing and `parec` recording (11025 Hz mono, and 44.1 kHz stereo with 10 ms fragments), the
  phone idle and with all 8 cores busy: the playing stream's buffer never under 12 ms. Wine's own
  playback (UTDeck's `sndtest.exe`, winmm) next to `parec`: the same. So neither the two clock families
  (44.1 and 48 kHz) nor the HAL running both directions breaks the output, and the message's first two
  leads were not it.
- The game's case is one program doing both. A new test does that:
  [`duplex.exe`](../tools/phone-debug/audio-duplex/duplex.c) plays through DirectSound and records
  through DirectSoundCapture (11025 Hz mono), and
  [`duplex-test.sh`](../tools/phone-debug/audio-duplex/duplex-test.sh) runs it in a throwaway Wine
  prefix and records the sink's monitor (what PulseAudio sends to the HAL) to count the gaps in the
  tone. 12 s of tone each:

| Case | Gaps of 2 ms or more | Silence in all |
| --- | --- | --- |
| Wine plays | 2 to 4 | 33 to 139 ms |
| Wine plays and records | 223 to 230 | 5.4 to 5.6 s |
| the same, the source suspended | 0 to 2 | up to 100 ms |
| Wine plays, `parec` records 44.1 kHz stereo, 10 ms | 0 to 2 | up to 29 ms |
| `pacat` plays, Wine records | 4 (at the start) | |

- Why, from Wine's trace (`trace+pulse` with timestamps): winepulse runs a timer per stream every
  10 ms, and each tick asks the server for the stream's timing (`pa_stream_update_timing_info`) and
  waits for the answer. Playing alone, a tick took 2.1 ms longer than its sleep (median, 595 ticks in
  6 s). Playing and recording: 11.2 ms (render, only 334 ticks) and 15.0 ms (capture), so the render
  side fell behind and ran dry 65 times in 6 s (its restarts after an underrun; 2 playing alone).
- The cause, in the droid source (`src/droid/droid-source.c`, `thread_func`): its IO thread reads the
  HAL back to back. Each read blocks until a full 20 ms buffer has been recorded, and the thread answers
  messages only in the moment between two reads. A record stream's latency query waits for that thread
  in PulseAudio's main thread (`pa_source_output_get_latency` sends a synchronous message), so each of
  Wine's capture ticks held the whole server for up to 20 ms, and the playback's requests waited with
  it. `parec` does not query, so it did not show this.

### A first fix: pacing the reads (2026-11-28, image `54d23395...`)

The first patch kept the reads in the IO thread but let it sleep in `pa_rtpoll_run`, where messages are
answered at once, until 2 ms before the next buffer was due. Live it fixed the playback (the gaps in 12 s
of tone from about 225 to 0 to 2, Wine's ticks 2.3 ms over their sleep), and it went into image
`54d23395...`. After that image's boot, a check of the recording itself
([`rec-rate.py`](../tools/phone-debug/audio-duplex/rec-rate.py): samples a second, counted from the first
sound, over 5 to 7 s) found it short: 85 to 87 % of the rate asked, at 44.1 kHz, 48 kHz
and 11025 Hz alike, against 100.3 % with the packaged library bound back over it. A test of the recording
belonged in the first round; the gap test only listened to the playback.

Why, from `strace` on the source's thread: this HAL is reached through HIDL's message queues, and each
read sends a request and waits for the HAL service's answer (12 to 15 ms of a 20 ms buffer with the
packaged library, then 3 to 7 ms of the read's own work and the thread's). The HAL records only while a
request is pending: any time between the end of one read and the next request is lost. The first
patch counted its 18 ms from the end of the thread's work, so each cycle took about 24 ms for 20 ms of
sound. Counted from when the read returned, with 4 ms to spare: 95 %, since the read itself costs this
HAL about 5 ms even when the data is there. Counted from the request: 100.3 %, but the read then
waited 12 ms in the HAL (median) and the playback gaps were back (223 to 231). With this HAL the reads
have to follow each other at once, and a thread that waits in them cannot answer messages.

### The fix: a reader thread

[pulseaudio-modules-droid-0001](../tools/pulseaudio-modules-droid/pulseaudio-modules-droid-0001-droid-source-read-the-HAL-in-a-thread-of-its-own.patch):
a reader thread (`droid-source-rd`, realtime as the IO thread) does the HAL's reads, back to back as the
packaged library did, and hands each buffer to the IO thread as a message on its own queue (which
takes several writers). The IO thread resamples and posts it as before and otherwise sleeps in
`pa_rtpoll_run`, so latency queries are answered at once.

- The IO thread starts the reader when the source opens, and stops it before the stream is suspended
  (every reconfiguration suspends first) or unlinked. A mutex held around each read makes the stop wait
  for the read in flight, so the stream is never suspended, reconfigured or closed while it is read.
  The buffer is posted outside the mutex, and the IO thread never takes it for a buffer.
- A buffer read before a stop is dropped by the IO thread: each carries the number of the reader's
  start it comes from, so one from before a reconfiguration (another format) is never posted.
- The silence posted while the stream is not valid, and a failed read, are paced by the buffer's length
  instead of looping at once.
- Timing only: rates, buffer sizes, volumes, gains and routes stay the vendor's.

Built by [tools/pulseaudio-modules-droid/build.sh](../tools/pulseaudio-modules-droid/build.sh) as the
package is (mer-hybris's tag 14.2.109 with UBports' `debian/patches` at `4ad1b20`, meson, Android API
30), cross-built in Docker against UBports' PulseAudio 16.1 headers; only `libdroid-source-30.so` is
taken, into [the overlay](../overlay/system/usr/lib/pulse-16.1+dfsg1/modules/). It links the same
libraries with the same RUNPATH and exports the same symbols as the packaged one; it also uses
PulseAudio's mutex, condition and sleep functions. SHA-256 `7131771e04d38075...`.

Live (the library bound over the packaged one from `/run`, with `exec`, since `/run` is `noexec`;
PulseAudio restarted; gone at reboot):

| Test | Packaged | The first fix (`54d23395...`) | The reader thread |
| --- | --- | --- | --- |
| Recording rate, 44.1 / 48 / 11.025 kHz | 100.3 % | 85 to 87 % | 100.2 to 100.3 % (also over 20 s) |
| Gaps in 12 s, Wine plays and records | 223 to 230 | 0 to 2 | 0 in 4 runs of 5, 2 in one |
| Gaps in 12 s, Wine plays only | 2 to 4 | 0 to 2 | 0 to 4 |
| Wine's ticks over their sleep, render / capture (median) | 11.2 / 15.0 ms | 2.3 / 2.0 ms | 2.4 / 2.0 ms, none over 10 ms |
| Playback restarts after an underrun in 6 s | 65 | 1 | 1 |

The playback buffer stays at 28 to 31 ms with the recording running, as playing alone. The few gaps
left come as often with the playback alone and with `parec` recording: Wine's playback in this test,
not the recording. Then 40 rounds of recordings started and stopped in 8 formats (8 to 48 kHz, mono and
stereo), with a second recording at 48 kHz stereo joining (the source reconfigures) and forced
suspends: PulseAudio kept running (the same process), nothing in its log, the source ended
reconfigured to the last format, and the rate was 100.2 % after.

Also seen, left as it is: about 20 % of a core goes into the source while anything records, before and
after the fix, whatever the rate asked; most of it is the HAL's read itself (about 5 ms of each 20 ms
read, through bionic's clock calls and the request), now in the reader thread.

To check after the next image: the library from boot, the recording rate, a call (the voice call path
does not use this source, but the microphone is the same), the Voice Recorder, and the game with its
voice chat (the maintainer).

## 18. MTP: the phone's files on a computer (2026-12-04)

The maintainer, while preparing the first public alpha: MTP was missed; back to stage 4 to fix it.
MTP (Media Transfer Protocol) is how a computer's file manager browses a phone's files over USB.
The status table had "MTP untested", and `90-device-specific-config.ini` hid the MTP modes and set
the default USB mode to "charging only", so a computer saw no files at all.

### What is seen

- Ubuntu Touch's `mtp-server` (a user service, started and stopped by
  `mtp-server-usb-moded-watcher` when usb-moded enters or leaves `mtp` or `mtp_adb`) speaks MTP
  through one file, `/dev/mtp_usb`. That file comes from Android's old kernel gadget function
  `f_mtp`.
- This GKI 6.1 kernel has no `f_mtp`: Google removed it from its common kernels after 4.9, and Android
  runs MTP over FunctionFS (`CONFIG_USB_F_FS=y`, which the kernel has) with its own userspace
  server. UBports' other GKI ports have the same gap; the Pixel 6a port hides the MTP modes, which
  this port copied.
- usb-moded itself is ready: UBports' `10-ubports-defaults.ini` sets the default mode `mtp` and
  `function_mtp = mtp.mtp`, a configfs function named `mtp`. This usb-moded can also run MTP over
  FunctionFS (Sailfish OS's way, `ffs.mtp` mounted at `/dev/mtp` for Sailfish's `buteo-mtp`), but
  UBports' `mtp-server` cannot speak FunctionFS.
- `mtp-server` offers storage only while the phone is unlocked: it follows Lomiri's greeter ("device
  was unlocked, adding storage"), so MTP as the default mode exposes nothing on the lock screen.
- `/dev/mtp_usb` gets `root:plugdev 0660` from Ubuntu Touch's own `85-android.rules`, and `phablet`
  is in `plugdev`. halium-gki's `70-qcom-common.rules` names a group `mtp` that does not exist; the
  later rule wins, and udev logged nothing about it.

Two ways to fix it: give the kernel an `f_mtp` again (as a module, so `boot.img` stays as it is), or
teach `mtp-server` FunctionFS (Android's `MtpFfsHandle`). The first is smaller and keeps UBports'
`mtp-server` and usb-moded configuration as they are; a UBports forum post reports the same for
another Halium 16 port on GKI 6.1 (`function_mtp = mtp.gs0`). Chosen: the module.

### The module: Qualcomm's `f_mtp` on 6.1

- Source: Qualcomm's `drivers/usb/gadget/function/f_mtp.c` and `include/uapi/linux/usb/f_mtp.h`
  from msm-4.19 (CodeLinaro `clo/la/kernel/msm-4.19`, branch `kernel.lnx.4.19.r20-rel` at
  `87ebecca`, 2022-11-01), the newest Qualcomm kernel that still carries it (LineageOS's 5.4 and
  later Qualcomm kernels do not). Google's own last copy is from 4.9. The copies in OnePlus's and
  Xiaomi's sm8250 kernels are the same file with the OEM's changes; Qualcomm's is the base here.
  Kept unchanged in `kernel/mtp/`.
- The port, `kernel/mtp/0001-usb-gadget-f_mtp-build-for-Linux-6.1-as-an-external-module.patch`:
  - `vfs_read()` and `vfs_write()` on kernel buffers no longer work in 6.1 (`set_fs()` is gone):
    `kernel_read()` and `kernel_write()` instead;
  - a negative transfer length is refused (as later Android kernels do);
  - the debug log goes to the kernel's debug messages, as Qualcomm's IPC log is a vendor module;
  - removed: the debugfs transfer statistics, the 32-bit ioctls (`mtp-server` is 64-bit), the
    ChipIdea limit (6.1's gadget has no `is_chipidea`), the exported MTP/PTP helpers (no `f_ptp`).
- Every symbol it needs is exported by this kernel (`usb_function_register`, `config_ep_by_speed`,
  `usb_os_desc_prepare_interf_dir`, `kernel_read` and the others; the kernel does not trim unused
  exports). `tools/build-mtp.sh` builds it as `ntsync.ko` is built: an external module against
  `out/kernel`, no warnings allowed (the kernel builds with `CONFIG_WERROR`), the vermagic checked,
  debug info stripped, signed with the build's key. `usb_f_mtp.ko` `8eaf3312...`, 49 KB; the build
  gives the same bytes again.
- Loaded at boot by `giuliac-mtp.service` (in `usb-moded.service.wants`), before usb-moded, which
  makes its `mtp.mtp` function as it starts. Loading only registers the function.
- `90-device-specific-config.ini`: the MTP modes allowed and no longer hidden, and no `mode=` line, so
  UBports' default `mtp` applies; `overlay-devel`'s `91-giuliac-devel.ini` allows them too.
  Development images still switch to `giuliac_dev` when the session starts.

### Live test (2026-12-04, with the maintainer's OK)

The module loaded from `/home/phablet`, the two usb-moded files as tmpfs copies bind-mounted over the
image's, usb-moded restarted (`tools/phone-debug/mtp-test.sh`). The test ran over Wi-Fi, since MTP
mode ends the `giuliac_dev` USB network. From the computer, `tools/phone-debug/mtp-host-test.py`
(ctypes over the computer's own libmtp, so no MTP tools to install) opened a session, listed the
storage, sent a file of random data to `Documents`, read it back, compared and deleted it.

| Test | Result |
| --- | --- |
| Module load, usb-moded restart | `mtp.mtp` made; `/dev/mtp_usb` `root:plugdev 0660` |
| `mtp` mode | the computer sees `1209:0002` "OnePlus Ace 5", interface `MTP`; `mtp-server` started |
| Session | model `PKG110`; one storage, 215.4 GiB (25.8 free); Documents, Music, Videos, Pictures, Downloads |
| 4 MiB, 64 MiB, 1 GiB | identical after the round trip; to the phone 34 to 38 MiB/s, from it 28 to 30 MiB/s |
| `mtp_adb` mode | interfaces `MTP` and `ADB Interface`; `adb shell` works; 16 MiB identical |
| Kernel log | no oops or BUG line |

- The link was USB 2.0 (480 Mbit/s, this computer's port), so the rates are about the cable's limit.
- `mtp-server` exits when the computer ends its session (its read gets an I/O error as the gadget
  goes offline) and systemd starts it again (`Restart=always`); one restart per session, as it is
  made to work.
- The first run failed by the test client's fault: it asked libmtp for its "unknown" file type before
  `LIBMTP_Init()`, got 0, which is a folder, so `mtp-server` made a folder and then refused the data
  ("Expected SendObjectInfo before SendObject"). It exited, and each restart read the rest of that
  transfer as malformed requests until systemd's start limit. The stray folder was removed, the client
  fixed (type 45, "Unknown filetype", read after `LIBMTP_Init()`), and a fresh `mtp-server` worked from
  the next mode switch.
- After the test: `giuliac_dev` again, the image's files, no tmpfs left; the module stays loaded until
  the next reboot.

To check after the next image: `giuliac-mtp.service` loaded before usb-moded; a computer's file manager
(GNOME Files, Dolphin, Windows Explorer) sees the phone with the screen unlocked and nothing while it is
locked; copying in both directions; a development image still on `giuliac_dev`.

## 19. adb, MTP and USB tethering lost until the USB mode is changed (2026-12-05)

The maintainer: the phone often drops off adb, and MTP and USB tethering go with it. Unplugging the
cable and plugging it in again does not help; switching to another USB mode in System Settings and
back does. The image was `32343f48...` (C1 and C2 of `docs/utcapture-port-items.md`).

Terms used here:
- The *gadget* is the USB device the phone shows a computer: a set of functions (adb, MTP, RNDIS
  networking) under `/sys/kernel/config/usb_gadget/g1`. Writing the controller's name
  (`a600000.dwc3`) to its `UDC` file *binds* it to the USB controller, and only then does a computer
  see the phone. usb-moded does this when it enters a mode.
- adbd's function is *FunctionFS*: adbd itself opens `/dev/usb-ffs/adb/ep0` (endpoint 0, the control
  endpoint), writes its descriptors there, and then gets events from the kernel on it: `BIND` (the
  gadget is bound), `ENABLE` (a computer configured it), `DISABLE` (the computer went away).

### What the journal showed

Three faults, which together explain the report.

1. **adbd crashes after a file sync.** Six segfaults (`adbd.service: Main process exited,
   code=killed, status=11/SEGV`) in two boots, each about a second after a file sync (`adb push` or
   `adb pull`) opened its PAM session (PAM is the Linux login framework; adbd opens a session for
   the sync so that encrypted folders can be read). One came right after a directory push into
   `/home/phablet`, which is the case stone's port noted and did not investigate (stone-ut
   `docs/roadmap-release.md`, "adbd sometimes segfaults on `adb push`"). Not one of the 49 sessions
   opened was logged as closed. The cause is in UBports' adbd patch
   `0020-services-Run-file-sync-operations-in-a-fork-with-PAM.patch`: its `start_pam_session()`
   ends the PAM handle (`pam_end`) on every path, also after the session opened, and returns the
   freed handle; when the sync ends, adbd calls `pam_setcred()` and `pam_close_session()` on it, in a
   thread of its own process. Linux-PAM finds no handlers in the freed handle and loads its
   configuration into it again, writing into memory that is in use elsewhere by then.
2. **When adbd dies, the whole gadget is unbound, and nothing binds it again.** The kernel closes
   adbd's endpoint 0 and unbinds the gadget (FunctionFS does this whenever endpoint 0 closes while
   the gadget is bound): adb, MTP (`mtp-server`: "request read returned -1: Input/output error" at
   the same moment) and RNDIS all go. systemd starts adbd again, adbd writes its descriptors and
   waits for a bind ("timed out while waiting for FUNCTIONFS_BIND, trying again", 837 times in one
   boot), but only usb-moded binds the gadget, and only when it changes mode. Hence the mode switch
   as the only way back. On Android the USB gadget HAL (the vendor service that manages the gadget)
   binds it again whenever adbd's endpoints are back; Ubuntu Touch has nothing in that role.
3. **adbd stops for good after a disconnect.** At 13:11 the cable was unplugged: adbd got `DISABLE`,
   began destroying its USB connection and never opened its endpoint again; at the replug USB
   networking came back (the stuck adbd still held endpoint 0, so the gadget stayed bound) and adb
   did not. Reproduced on purpose (14:15, with the maintainer unplugging), with adbd's threads read
   from `/proc`: no worker thread left, the monitor thread sleeping in `StopWorker()`'s loop, the
   main thread waiting in the connection's destructor for the monitor thread. `StopWorker()`
   interrupts the worker every 100 ms until `pthread_kill(worker, 0)` returns `ESRCH`. Android's C
   library returns `ESRCH` once a thread has exited; glibc 2.34 and later returns 0 for a thread that
   has exited but has not been joined (checked on this computer's glibc 2.43; the phone has 2.39), so
   the loop never ends. This is also item 1's "adbd got `FUNCTIONFS_ENABLE` and 14 ms later
   `FUNCTIONFS_DISABLE` ... never got another enable" (2026-11-26).

Also seen: usb-moded stayed in `rndis_adb`, with the gadget bound, while the cable was out (the "usb"
supply read `online=0` and the Type-C partner was gone), so a replug resets nothing in usb-moded either.
Not needed for the fix below; noted. (Corrected after the boot check: usb-moded does leave the mode,
about 10 s after the unplug; the unplugs above were about 10 s or shorter.)

### The fixes

- **adbd, rebuilt with two patches** (`tools/adbd/build.sh`, the package's own source: Android's
  `packages/modules/adb` at `android-14.0.0_r45` with UBports' `packaging/adbd` at `6391ffe9`,
  cross-built with Clang as `debian/rules` does). The build without the patches has the same 436
  dynamic symbols, needed libraries and runpath as the packaged `adbd` (`794973fa...`).
  - `adbd-0001-services-keep-the-sync-services-pam-handle-until-its-session-is-closed.patch`: the
    handle is returned only when the session is open, and ended after the session is closed
    (`pam_setcred(PAM_DELETE_CRED)`, `pam_close_session()`, `pam_end()`, the order adbd-pam-session
    uses). Also `username` starts as NULL, which the first error path freed uninitialized.
  - `adbd-0002-daemon-usb-dont-wait-forever-for-a-usb-worker-thread-that-has-exited.patch`: the
    worker thread sets a flag when it exits (a scope guard, so on every return path), and
    `StopWorker()` interrupts it until the flag is set.
  - `overlay/system/usr/bin/adbd` `6ecb71f9...` (built twice from the same patches, the same bytes);
    `tools/build-rootfs.sh` stops if the root filesystem's adbd is not `794973fa...`.
- **The gadget bound again by `usb-recheck.py`** (`giuliac-usb-recheck.service`, the watcher of item 1).
  With 0002, adbd closes endpoint 0 at every disconnect and opens it again at once, as on Android, so
  every unplug unbinds the gadget (seen in the second unplug test: RNDIS did not come back either).
  The watcher now also follows the controller's `udc` change events, which come with every bind and
  unbind, and binds the gadget again within 10 s when it is unbound, usb-moded is settled in a mode
  whose configuration has adbd's function (`ffs.adb`), and adbd's endpoints are ready
  (`/dev/usb-ffs/adb/ep1`). It leaves the gadget alone while usb-moded reports `busy`: during a mode
  change usb-moded starts adbd before it links the mode's functions, and binds the gadget itself
  afterwards. usb-moded writes the controller's name only when it differs from what is there
  (`configfs_write_udc()`), so a bind by the watcher never makes its write fail. The same covers a
  crash: the unbind's event, then adbd's restart, then the bind.

A first version bound the gadget from an `ExecStartPost=` of adbd.service (when adbd starts outside a
mode change). It worked for crashes and restarts, but not for a disconnect, where adbd does not
restart; it was replaced by the watcher before it reached an image.

### Live test (2026-12-05, with the maintainer's OK)

Over SSH on the home network (Wi-Fi), so USB could drop without losing the phone. The adbd build and
`usb-recheck.py` as tmpfs copies bind-mounted over the image's, `giuliac-usb-recheck` restarted, adbd
restarted (`tools/phone-debug/adbd-usb-fix-test.sh`, which also records usb-moded's mode, the "usb"
supply, the Type-C partner, the gadget's `UDC` and the controller's state to
`/run/giuliac-usb-watch.log` on every change).

| Test | Result |
| --- | --- |
| Packaged adbd, 420 syncs into `/tmp` (small and 5 MB files, with shells and a parallel stream) | no crash: it does not come on demand (the real ones were directory and multi-MB pushes into `/home/phablet`, which this test did not do) |
| adbd 0001, 300 pushes and 100 pulls | no crash, no restart; every one of the 403 sessions opened was closed (the packaged adbd: 0 of 461); the pulled 5 MB file identical |
| adbd restarted outside usb-moded | gadget unbound, bound again, adb and RNDIS back in under a second |
| adbd killed with SIGSEGV | `UDC` empty ("not attached") at once; bound again, `configured` 1.1 s after the kill; no bind waits |
| Unplug and replug, adbd with 0001 only | adbd stuck as in fault 3 (threads read from `/proc`); adb gone, RNDIS back |
| Unplug and replug, adbd with 0001 and 0002, no watcher | adbd opened its endpoint again at once; the gadget was unbound and stayed so: adb and RNDIS gone (bound by hand) |
| Gadget unbound by hand, with the watcher | bound again 50 ms later (and once more after adbd's own close), adb back |
| Unplug for 10 s and replug, adbd 0001 and 0002 with the watcher | `DISABLE`, endpoint opened again, gadget bound again 0.1 s later with the cable still out; at the replug the computer saw RNDIS and adb at once, no mode change |

Not tested: MTP mode with the watcher (the test ran in `rndis_adb`; MTP is another function of the
same gadget, bound the same way), and the image itself.

On the phone until the next reboot: the two bind mounts and their tmpfs (`/run/giuliac-adbd`), the
recorder (`giuliac-usb-watch`, a transient unit) and its log. In `/home/phablet`: `adbd`,
`usb-recheck.py`, `adbd-bind-gadget.sh` (the first version) and `adbd-usb-fix-test.sh`.

Image with both (2026-12-05): `ubuntu.img` `07182aff...`, `userdata-ut.img` `69076854...` (log
`out/build-rootfs-usb.log`); read back from the image: `usr/bin/adbd` `6ecb71f9...` (0755),
`usb-recheck.py` `91d7bea8...` (0755), the new `giuliac-usb-recheck.service`, and only
`zz-giuliac-ffs-ready.conf` in `adbd.service.d` (the first version's drop-in is not in it). Sent over
USB networking (10.42.0.1), checksum checked on the phone. To check after its reboot: adbd and the
watcher from the image with no mounts; `adb push` and `adb pull` sessions logged as closed; an unplug
and replug, and a crash (`systemctl kill -s SEGV`), each bring adb back by themselves; MTP mode after
an unplug.

### The boot check (image `07182aff...`, 2026-12-05, boot at 14:39)

- adbd (`6ecb71f9...`) and `usb-recheck.py` (`91d7bea8...`) read from the image, no mounts; the test
  leftovers in `/run` gone. Failed units: `console-setup` (always) and `usb-moded-tethering`, the same
  boot race as on 2026-12-04 (the saved `rndis_adb` started tethering, `giuliac_dev` took over 2 ms
  later). usb-moded bound the gadget itself at boot; the watcher did nothing then; no bind waits.
- 60 pushes and 20 pulls (`/tmp`): 80 sessions opened, 80 closed, no crash, the pulled file identical.
- adbd killed with SIGSEGV (`giuliac_dev`): the watcher bound the gadget 0.7 s after the kill, adb and
  RNDIS back 1.1 s after it.
- Unplug for about 15 s and replug, `giuliac_dev` (the maintainer): `DISABLE`, the gadget bound again
  0.2 s later; usb-moded left the mode 10 s after the unplug (so a longer unplug goes this way); at the
  replug usb-moded again missed the late `online` (item 1), the watcher replayed it, `giuliac_dev` and
  adb back about 4 s after the plug-in, by themselves.
- MTP with adb, set for the session only (`usb_moded_util -s mtp_adb`; the saved mode stayed
  `giuliac_dev`): unplug and replug (about 17 s): the watcher bound the gadget at the unplug in
  `mtp_adb`; at the replug usb-moded went back to the saved mode, as it does, so MTP was checked with
  the gadget unbound by hand instead (the same teardown as at a disconnect): bound again 150 ms later;
  a 16 MiB file to the phone's Documents and back through KDE's MTP support (`kioclient`, since KDE's
  `kiod6` held the device and the libmtp client could not open it), identical before and after, then
  deleted. Back to `giuliac_dev`.

**Done**: adb, MTP and USB networking come back by themselves after an adbd crash or an unplug, without
a mode change.

### usb-moded binding the gadget itself (2026-12-06)

The watcher's binding, written again in C inside usb-moded, for UBports (`docs/stage7-sharing.md`,
Done 2026-12-06: usb-moded !28). With configfs, usb-moded also watches the `udc` subsystem. On an
event its worker thread checks the gadget, after any mode switch in progress and without cutting one
short. If a mode usb-moded set up is active and `UDC` is empty, it writes the controller's name every
200 ms for up to 10 s. It stops early if a mode is requested, and logs "gadget could not be bound
again" when the time runs out. Not in the image: the port keeps the watcher until a usb-moded with
this is in UBports' repository.

Live test (with the maintainer's OK), over SSH on Wi-Fi: an arm64 cross build of the packaging branch
(`usb_moded` `91a8ea88...`) as a tmpfs copy bind-mounted over the image's (`9f526143...`, the package's
binary), and a copy of `usb-recheck.py` with only its binder not started (`tools/phone-debug/
usbmoded-rebind-test.sh`). The cross build without the patch has the same `.text` size, needed
libraries and dynamic symbols as the package's binary; 57 bytes differ. adb was timed from the
computer.

| Test | Result |
| --- | --- |
| adbd killed with SIGSEGV (`giuliac_dev`) | usb-moded bound the gadget again after 600 ms; adb back in 0.9 s, RNDIS back; the watcher did nothing |
| adbd restarted | bound again after 400 ms; adb back in 0.8 s |
| Gadget unbound by hand | bound at once; adbd then reopened its endpoint (as 0002 does), bound again after 200 ms; adb back in 0.5 s |
| adbd stopped | 10 s of retries, "gadget could not be bound again", nothing more; adbd started and bound by hand afterwards |
| Mode changes (`charging_only`, `mtp_adb`, back to `giuliac_dev`) | no bind attempts |
| adbd killed with SIGSEGV in `mtp_adb` | bound again after 600 ms; adb back in 0.9 s; the MTP storage opened and listed through KDE (`kioclient`; it refused while the phone was locked) |
| Unplug about 7 s, then about 3 s (the maintainer) | the gadget bound again within 0.2 s of adbd's `DISABLE`; usb-moded left the mode 5.5 s and 1.4 s after the unplug, both before the replug; at the replug the watcher's replay (item 1) brought `giuliac_dev` back |
| The controller's `soft_connect` set to "disconnect" for 2 s, the cable still powered | adbd reopened, the gadget bound again 0.09 s after the drop and enumerated again by the computer 0.43 s after its disconnect; mode kept, adbd not restarted |

Afterwards `remove`: both files the image's again, the tmpfs and the copies in `/tmp` gone,
usb-moded, the watcher and adbd active; only `console-setup` failed (always).

How soon usb-moded leaves the mode after an unplug varies: 10 s in the boot check above, and
1.4 s and 5.5 s here (both counted on the phone from adbd's `DISABLE`). It depends on when the "usb"
supply reports `online=0`. A replug before then finds the mode kept; this is the case the binding is
for, together with a host suspend, which `soft_connect` stands in for.

## Events

- 2026-11-26: document started; item 1 begun.
- 2026-11-26: both modems up (ofono binder AIDL config); mobile data works live (connectivity
  stand-in library and AIDL netd stub); image `5736fed6...` with both and the Fizz apndb sent.
- 2026-11-26: 5G data confirmed after the reboot; IMS registers (ofono QTI extension); call audio
  through the new AIDL qcrilam bridge, calls confirmed; image `83c07671...` sent.
- 2026-11-26: the ringback tone was reversed (the QTI extension's AIDL START/STOP values);
  one-byte patch of the plugin at build time, source patch for upstream; image `fbe128c5...`
  confirmed (ringback and voice).
- 2026-11-26: MMS fixed (stale Vidéotron MMS settings in the saved context; stone's route
  service, made to re-add the routes NetworkManager drops); confirmed both ways with Wi-Fi on
  and off.
- 2026-11-26: item 2 (Bluetooth) begun, ahead of audio; `/dev/vhci` was missing; our build's
  `hci_vhci.ko` loaded live, bluebinder and BlueZ up, scanning works.
- 2026-11-26: after the reboot, the first bluebinder start races the HAL's cold start (kernel's 2 s
  HCI Reset timeout); helper that restarts bluebinder once the HAL is warm, tested live.
- 2026-11-26: the toggle and flight mode blocked `bt_power`, which cuts the chip's power behind the
  HAL; `/dev/rfkill` root-only (the toggle now uses BlueZ), and a watcher that stops and restarts
  bluebinder around flight mode; both tested live.
- 2026-11-26: earbuds (media) and keyboard confirmed; call audio over Bluetooth fails at the audio HAL's
  SCO route (item 3); image `266d31b8...` sent.
- 2026-11-26: boot with `266d31b8...`: rfkill fixes work, keyboard reconnects; the first bluebinder
  start still hung (HAL failed: reset GPIO held by btpower); the helper now also recovers from a
  HAL failure, tested live.
- 2026-11-26: boot with `c0be5990...`: Bluetooth at 19.7 s; the helper restarted good starts as
  failed (checked too early); it now waits up to 4 s for ready, tested live.
- 2026-11-26: boot with `3d95f8a9...`: Bluetooth at 18 s with one justified restart; item 2 done
  apart from call audio (item 3).
- 2026-11-26: item 3 (audio) begun; no microphone source (24-bit input in the audio policy); a
  16-bit copy of the policy, tested live: recording works.
- 2026-11-26: call uplink: the phone's processed uplink recorded during a choppy call sounds
  smooth; the next call was smooth with nothing changed; cause unknown, watch. `ims_rtp_daemon`
  restart loop found.
- 2026-11-26: USB earphones: the HAL's USB offload plays to them (live test); enabling the droid
  module's own USB detection froze the phone (host ALSA and DSP offload on the same device).
- 2026-11-26: USB earphones through the DSP's USB offload (droid `usb_devices`, no
  `module-udev-detect`): playback without pops, recording, calls, hotplug; confirmed live.
- 2026-11-26: image `d41f0821...` installed: recording and USB earphones work after the reboot.
- 2026-11-26: Bluetooth calls: legacy SCO setup in our hci_vhci (data path), and the HAL told
  about the headset (`bt-sco-hal.py`); calls clear both ways, live.
- 2026-11-26: adb lost after the USB earphones: usb-moded missed the cable coming back (item 1);
  recovered by replaying the supply's udev event.
- 2026-11-26: image `505de4fc...`: the first Bluetooth call after the reboot was muffled, the
  next ones normal (cause unknown); music in one earbud after a call (likely the earbuds).
- 2026-11-26: Bluetooth calls with only the ringback tone: telephony-service-handler crashed in
  libpulse at the end of a call, and its D-Bus restart kept the dead call; a clean restart fixed it.
- 2026-11-26: after a handler crash, Mission Control is restarted too (drop-in); simulated crash
  recovered by itself, calls confirmed.
- 2026-11-26: the first Bluetooth connection after boot was muffled (the helper's order and its
  extra disconnect), earbuds did not reconnect at boot (stone's autoconnect), Wi-Fi renamed to
  wlp1s0 (link file pinning wlan0); all fixed live except the rename (at boot).
- 2026-11-26: image `03d4abf0...`: Wi-Fi, earbuds at boot, first call confirmed; Wi-Fi Aware
  interface no longer renamed; the journal's lost first 35 s (RTC date, vacuum): clock-epoch.
- 2026-11-26: clock-epoch kept the start of the boot; 5 to 35 s still lost (8 MB files rotating at
  the 500 MB limit); development journal 2 GB with 128 MB files.
- 2026-11-26: usb-moded misses a cable whose `online` is set after its event: usb-recheck.py
  replays it on Type-C events; adb back by itself after the earphones (live).
- 2026-11-26: after host mode rndis0 is left on the removed gadget device (usb-moded's network
  modes fail); the watcher recreates the RNDIS function; confirmed live.
- 2026-11-26: `ims_rtp_daemon` restart loop (no DPL config without Android's IMS framework):
  disabled through the Halium overlay; IMS still registered.
- 2026-11-26: image `be670c24...`: VoLTE and MMS confirmed; the IMS media daemon no longer
  starts; the journal keeps the whole boot.
- 2026-11-26: item 4 (haptics): hfd-service on the vendor's AIDL vibrator HAL, short vibrations as
  its CLICK effect (preload library); confirmed live.
- 2026-11-26: Qualcomm's time_daemon set the clock back to 1970 at boot (the journal's 7 to
  35 s lost); run without SYS_TIME through the Halium overlay.
- 2026-11-26: image `fffc823b...`: the clock no longer goes back to 1970; the journal keeps the
  whole boot; item 4 done.
- 2026-11-26: item 5 (sensors): all sensors read; automatic brightness needed repowerd's device
  config (the vendor's curve, stone's generator) and repowerd ordered after sensorfwd; confirmed
  live.
- 2026-11-26: image `8224f862...`: automatic brightness from boot; compass confirmed; no GNSS
  fix outdoors in about 2 min, though the engine has orbit data; capture tool for a longer run.
- 2026-11-26: outdoors, a first fix in 32 s and Pure Maps finds the position (the maintainer).
  XTRA blocked on the network state and on the vendor's Java certificate service; both
  replaced (`gnss-netstate.py`, `gnss-cacert.py`), tested live.
- 2026-11-26: image `37110c5e...`: both services from boot; xtra-daemon's network time fetch
  took the certificate service's answer; item 5 done.
- 2026-11-26: test files removed from the phone. Item 6 (fingerprint) begun: an optical
  under-display sensor on an AIDL HAL that handles the touches itself; biometryd main built
  and running live; the illumination (HBM and the spot) is what is missing.
- 2026-11-26: enrollment works (the key agreement keystore2 would run, the panel's local HBM
  spot and the fingerprint driver's UI ready message, by hand and by the helper); the lock screen
  did not use it (Lomiri's Biometryd module had found no service at its start); image
  `a9585da6...` with all of it.
- 2026-11-26: after the reboot: the matches were refused only because the first unlock after a
  boot is a login; the glow stayed because lifts after a capture go unlogged (the helper now
  reads the touchscreen too). The maintainer: the correct finger unlocks, a wrong one does not.
- 2026-11-27: image `240862cd...`: clean boot; the helper could send to its own netlink socket
  (port lookup), fixed; image `76ed545f...`.
- 2026-11-27: screen off unlock and haptic feedback: Lomiri patch (identify with the screen off,
  haptics) and the helper wakes the screen; image `cf9a4519...`.
- 2026-11-27: both work; the failure buzz had changed Lomiri's shared haptic effect, so it now
  has its own; image `90416413...`.
- 2026-11-27: image `90416413...`: a second finger enrolled, everything about the fingerprint
  works (the maintainer); item 6 done.
- 2026-11-27: item 7 (cameras) begun: the Flashlight switch fixed (torch LED permissions, udev
  rule, confirmed live); 60 fps blocked in three places (the camera app, the camera plugin's
  fixed 15/30, the vendor's camcorder profile at 30).
- 2026-11-27: 60 fps: the camcorder profile's limit raised in a copy (the maintainer's choice),
  the camera plugin rebuilt with 60, a 30/60 fps setting in the camera app; 1080p60 and 4K60
  measured at 59.96 to 59.97 fps (live).
- 2026-11-27: image `4a066f23...`: the Flashlight rule and the 60 fps pieces in place from boot.
- 2026-11-27: hardware video decoding confirmed; the front camera has no 60 fps mode, so the app
  uses 30 there and hides the setting; item 7 done.
- 2026-11-27: item 8: the alert slider sets ring, vibrate or silent (a service reading the
  driver's position after its key); confirmed live.
- 2026-11-27: the IR emitter already works through the vendor's AIDL HAL; `giuliac-ir` (stone's
  tool, sending through the HAL) turned the maintainer's Samsung TV off.
- 2026-11-27: NFC: the SN220 got no HAL configuration (the binder plugin reported power too
  early) and rejected the active poll mode (libncicore); both patched and rebuilt; a bank card
  read as ISO-DEP Type 4A/4B, power off and on with the screen works; item 8 done.
- 2026-11-27: image `abf06e2f...`: NFC from boot, the card read again (the maintainer).
- 2026-11-27: item 9 (charging) begun: "4539 hours until full" is the OPlus driver's
  `charge_now` (the USB voltage) and `current_now` (mA); UPower rebuilt with two udev properties
  for them, a udev rule sets them; sane values live. Offline charging: UT's charger generator
  does not read `androidboot.mode` from `/proc/bootconfig`, where this bootloader puts it.
- 2026-11-27: offline charging: three tests (power off with the cable in, twice; plugged in
  while off): a real power-off each time, the PMIC powers on for the charger, the bootloader boots
  normally; the same on ColorOS and OxygenOS (the maintainer); skipped; item 9 done.
- 2026-11-27: item 10: deep sleep works (the maintainer), thermal profiles moved to stage 3;
  AppArmor: `apparmor.service` failed on lxc-android-config's cache-wipe helper (not a
  system-image install); the helper's failure ignored; 162 profiles, confined services live.
- 2026-11-27: confined services tested by the maintainer (music, ringtone, video, call, SMS,
  Morph), only known harmless denials; item 10 done; image `da78314c...`.
- 2026-11-27: image `da78314c...`: AppArmor active from boot, 162 profiles, the services confined.
- 2026-11-27: before stage 3: kernel messages out of the journal (UT's defaults) and usb-moded's
  debug log off in development images; the GNSS HAL's QHDC loop found (stage 3).
- 2026-11-27: image `0d0b5222...`: the journal quiet (3 lines a minute, the check's own); stage 4
  done, ready for stage 3.
- 2026-11-27: item 11 (Wi-Fi with the screen off): suspend had never succeeded (item 10's note
  corrected); three blockers: Bluetooth's HCI commands at suspend (vhci patch 0002), no
  Wake-on-WLAN trigger (NetworkManager default, magic packet), the unfiltered LE background
  scan (BlueZ LL privacy); all three live: the phone suspends, Wi-Fi stays connected and
  reachable.
- 2026-11-27: image `dc15fe30...`: the three fixes active from boot (WoWLAN magic packet,
  `no_suspend_notifier=Y`, the keyboard in the accept and resolving lists); the keyboard and the
  earbuds reconnect by themselves (the maintainer).
- 2026-11-27: the quiet run on image `dc15fe30...` (Bluetooth on): 121 suspends, 15 failed
  attempts (wake events), 291 s asleep in 8 minutes, 54 of 54 probes answered, no Wi-Fi drop.
- 2026-11-27: the keyboard, asleep after the run, reconnected at a keypress (the maintainer;
  the filtered background scan); item 11 done.
- 2026-11-27: item 12 (GNSS QHDC wait): the HAL's crowdsourcing part waits for ever for QMS's
  `IQHDC`; QMS is stuck at start: its child processes cannot switch SELinux domain (no SELinux
  on UT) and hang in `exit()`.
- 2026-11-27: QMS run as on stock (the maintainer): `setcon` stub preloaded by an overlay
  `qms.rc`; live: `IQHDC` registered, the loop stopped, no internet socket from QMS.
- 2026-11-27: image `45e33d95...`: QMS starts by itself with `IQHDC`; no QHDC lookups from boot.
- 2026-11-27: item 13 (crtc_event): Mir keeps HWC vsync on, and DRM switched vblank off after
  every event, powering the display hardware down and up 120 times a second (25 % of a core);
  vblank kept on: 0.1 %, and 3 to 5 mA less with the screen on (measured with the maintainer).
- 2026-11-27: image `5d3faa59...`: the vendor's `init.qcom.early_boot.sh` writes -1 after the
  tmpfiles line; overriding the vendor's value with 0 (the maintainer), through an overlay copy
  of the script.
- 2026-11-27: image `272d69a0...`: `vblankoffdelay` 0 from boot, `crtc_event` 0.8 % with the
  screen on; item 13 done.
- 2026-11-27: item 14: the Bluetooth toggle did nothing (the indicator never fell back to BlueZ's
  `Powered` when `/dev/rfkill` was not writable); the indicator patched and rebuilt; live, the earbuds
  disconnect at off and reconnect at on (the maintainer).
- 2026-11-27: item 15: Bluetooth music quiet until a call: the earbuds' remembered AVRCP volume (40 of 127)
  under the slider; `giuliac-bt-volume` sets a new Bluetooth sink to 100 %; live, normal level (the maintainer).
- 2026-11-27: image `b9d3ff7c...`: the earbuds at full device volume from boot, music at the normal level (the maintainer); item 15 done.
- 2026-11-27: item 16: bonded game controllers drop about 5 s after they reconnect (the kernel's L2CAP key size
  check before the key size is read; spacewar's issue); upstream's fix backported to the stock `bluetooth.ko`,
  built with the stock interface and bound over the system_dlkm one; image `85b43e63...`.
- 2026-11-27: image `85b43e63...`: bonded controllers reconnect reliably (the maintainer); item 16 done.
- 2026-11-28: item 17 (UTDeck's P10): playback broke up while the same program recorded (a game with
  voice chat); the droid source's IO thread answered PulseAudio's latency queries only between blocking
  HAL reads, which held the server for up to 20 ms each; patched to wait for the next buffer where it
  answers messages. Live: gaps in 12 s of tone from about 225 to 0 to 2.
- 2026-11-28: image `54d23395...` (item 17's first fix): boot clean, but the recording 13 to 15 % short
  (this HAL records only while a read is pending); the fix redone as a reader thread: the rate 100.2 %,
  the gaps 0 to 2, 40 rounds of format changes and suspends without a fault.
- 2026-11-28: image `e527a0f0...`: item 17's reader thread from boot (`droid-source-rd`, realtime), boot
  clean; the recording 100.0 to 100.4 % at 44.1 kHz, 48 kHz and 11025 Hz.
- 2026-12-04: item 18 (MTP), found missing before the first public alpha: Qualcomm's `f_mtp` ported to 6.1
  as an external module (`usb_f_mtp.ko` `8eaf3312...`), loaded before usb-moded; the MTP modes allowed
  again, with UBports' default `mtp`. Live: 4 MiB to 1 GiB round trips identical, `mtp_adb` with adb,
  no kernel error.
- 2026-12-04: development image with item 18: `ubuntu.img` `9422ecb5...`, `userdata-ut.img` `c28a8a07...`
  (read back from it: `usb_f_mtp.ko` `8eaf3312...`, `giuliac-mtp.service` linked in
  `usb-moded.service.wants`, both usb-moded files); sent over USB (checksum checked on the phone).
- 2026-12-04: installed (a boot at 00:26): the module, its unit, both usb-moded files, Xwayland and Mir
  read back from the phone the same as the image; `giuliac-mtp.service` done at 2.7 s, usb-moded started
  at 5.6 s and made `mtp.mtp`; `console-setup` the only failed unit; no error kind that the boot before
  did not have; no GPU fault. The maintainer chose MTP in System Settings (it was on USB tethering):
  that turned developer mode off, as a mode without adb does, and turning it on again gave `mtp_adb`;
  MTP worked from the maintainer's computer.
- 2026-12-05: item 19: adb, MTP and USB tethering lost until a mode change. Three faults: adbd crashes
  after a file sync (a freed PAM handle in UBports' patch), the gadget left unbound after adbd closes
  its endpoint, and adbd stuck after every disconnect (glibc's `pthread_kill`). adbd rebuilt with two
  patches, and `usb-recheck.py` binds the gadget again; crash, restart, unbind and a real unplug all
  recovered by themselves in the live test.
- 2026-12-05: image `07182aff...` with the adbd build and the watcher; sent over USB (checksum checked
  on the phone).
- 2026-12-05: boot check of `07182aff...`: adbd and the watcher from the image; 80 sync sessions all
  closed; a simulated crash and two unplugs recovered by themselves; MTP after the gadget was bound
  again; item 19 done.
- 2026-12-06: item 19: the gadget binding written into usb-moded and offered to UBports (!28); live
  test of a cross build in tmpfs, with the watcher's binder off: crash, restart, unbind, a data line
  drop with the cable powered and MTP all recovered by usb-moded alone; adbd stopped gave up after 10 s;
  restored afterwards.
