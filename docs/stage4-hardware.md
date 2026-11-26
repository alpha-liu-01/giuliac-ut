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
| Speaker | working; earpiece, microphones, headsets untested |
| Cameras (front, rear) | working; flash, video recording, hardware video decoding untested |
| Charging | working (charging indicator); battery percentage, offline charging untested |
| Wi-Fi | working (ssh over Wi-Fi); drops with the screen off (stage 3 or item 10) |
| USB | networking, ssh and adb (`giuliac_dev`, development images); MTP untested |
| Storage | userdata grown to the whole partition (stage 2) |
| **Baseband** | modems, IMEIs, SIM, 5G data, VoLTE calls with sound and ringback, SMS, MMS (Wi-Fi on or off) work (item 1); other call audio routes, SIM 2 open |
| Bluetooth | not working |
| Haptics | not working |
| Fingerprint | `biometryd.service` fails |
| AppArmor | `apparmor.service` fails |
| Sensors, rotation, GNSS, alert slider, IR, NFC | untested |

## Order

1. Baseband: modem, SIM, IMEI, calls, SMS, data, VoLTE, MMS (Fizz, Canada; stone's notes for the
   same carrier).
2. Audio beyond the speaker: earpiece, microphones, call audio, headsets.
3. Bluetooth.
4. Haptics.
5. Sensors and rotation, proximity, GNSS.
6. Fingerprint (`biometryd`).
7. Cameras: flash, video, hardware video decoding.
8. The alert slider, IR, NFC.
9. Charging: battery percentage, offline charging (read only, never configured).
10. Power: deep sleep, battery life, thermal profiles; AppArmor.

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

Still open in item 1: SMS (over IMS now), MMS, call audio on other routes (speaker, USB,
Bluetooth: may overlap item 2), the second SIM slot, the IMS extension's reply parsing
(upstream).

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
