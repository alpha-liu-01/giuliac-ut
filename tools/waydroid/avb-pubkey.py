#!/usr/bin/env python3
"""avb-pubkey.py KEY.pem OUT: an RSA key's public half in the form Android's modules (APEX) carry,
the same bytes as "avbtool extract_public_key" (AvbRSAPublicKeyHeader), without the Android tree."""
import re
import struct
import subprocess
import sys

key, out = sys.argv[1:]
text = subprocess.run(["openssl", "rsa", "-in", key, "-noout", "-modulus", "-text"],
                      check=True, capture_output=True, text=True).stdout
n = int(re.search(r"^Modulus=([0-9A-F]+)$", text, re.M).group(1), 16)
if "publicExponent: 65537 " not in text:
    sys.exit("avb-pubkey: the public exponent must be 65537")
bits = n.bit_length()
n0inv = 2 ** 32 - pow(n, -1, 2 ** 32)
rr = pow(2, 2 * bits, n)
with open(out, "wb") as f:
    f.write(struct.pack("!II", bits, n0inv) + n.to_bytes(bits // 8, "big") + rr.to_bytes(bits // 8, "big"))
