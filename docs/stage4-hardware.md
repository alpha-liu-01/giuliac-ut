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
| **Bluetooth** | adapter, toggle, flight mode, earbuds (media) and keyboard work (item 2); call audio over Bluetooth: item 3 |
| Haptics | not working |
| Fingerprint | `biometryd.service` fails |
| AppArmor | `apparmor.service` fails |
| Sensors, rotation, GNSS, alert slider, IR, NFC | untested |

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
