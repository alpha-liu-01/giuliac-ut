#!/usr/bin/python3 -I
"""Fix the ringback tone direction in ofono-binder-plugin-ext-qti 0.0.1's qtibinderpluginext.so.

The extension's AIDL handler of IImsRadioIndication.onRingbackTone(ToneOperation) starts the tone
on 1 and stops it on anything else (qti_radio_ext_aidl.c: "tone == 1", from a comment "INVALID =
0, START = 1, STOP = 2"). This vendor (vendor.qti.hardware.radio.ims V12) sends 2 when the far
end starts ringing (one second after ALERTING) and 1 just before the call becomes ACTIVE, so the
tone was silent while ringing and played from the answer on (giuliac-ut docs/stage4-hardware.md,
item 1). The one comparison, "cmp w3, #0x1" at 0x9260, becomes "cmp w3, #0x2": start on 2, stop
on anything else. The same change in source, for upstream: patches/ofono-binder-plugin-ext-qti/.
Checks the input and the output by SHA-256, so another build of the package fails loudly.
usage: patch-qti-ringback.py IN OUT
"""
import hashlib
import sys

IN_SHA256 = "5e7798697ea8d10d5de373ea9cedc98a731776f6f46659321d54376f2622d25f"
OFFSET = 0x9260
OLD = bytes.fromhex("7f040071")   # cmp w3, #0x1
NEW = bytes.fromhex("7f080071")   # cmp w3, #0x2


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    data = bytearray(open(sys.argv[1], "rb").read())
    got = hashlib.sha256(data).hexdigest()
    if got != IN_SHA256:
        sys.exit("%s: SHA-256 %s, expected %s (another build of the package?)" % (sys.argv[1], got, IN_SHA256))
    if data[OFFSET:OFFSET + 4] != OLD:
        sys.exit("%s: unexpected bytes at 0x%x" % (sys.argv[1], OFFSET))
    data[OFFSET:OFFSET + 4] = NEW
    open(sys.argv[2], "wb").write(data)
    print("qtibinderpluginext.so: ringback START on 2 (0x%x), SHA-256 %s" % (OFFSET, hashlib.sha256(data).hexdigest()))


if __name__ == "__main__":
    main()
