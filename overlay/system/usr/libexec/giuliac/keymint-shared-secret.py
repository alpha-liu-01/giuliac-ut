#!/usr/bin/python3 -I
"""Run the HMAC key agreement that Android's keystore2 runs at boot.

docs/stage4-hardware.md, item 6. The secure apps behind KeyMint sign and check hardware auth
tokens with a key they agree on at every boot: keystore2 asks every
android.hardware.security.sharedsecret.ISharedSecret instance for its parameters
(getSharedSecretParameters, transaction 1), gives the whole list to each
(computeSharedSecret, transaction 2), and checks that all of them return the same sharing check.
This Halium system image has no keystore2, so the key was never agreed, and the gatekeeper's
verify() failed (service specific error -1, "IKMHal_sendCmd failed ... -10020"): no auth
token, so fingerprint enrollment could not start.

The instances are the ones the vendor declares: default (KeyMint) and strongbox. StrongBox lives
on the secure element and needs Android's OMAPI service, so its getSharedSecretParameters throws
here; as keystore2 does, an instance that fails is left out. Runs once at boot, before biometryd.
"""
import sys
import time

import gbinder

IFACE = "android.hardware.security.sharedsecret.ISharedSecret"
INSTANCES = ("default", "strongbox")
TX_GET_PARAMETERS, TX_COMPUTE = 1, 2
WAIT_S = 60


def log(msg):
    print(msg, flush=True)


def append_bytes(req, data):
    req.append_int32(len(data))
    padded = data + b"\0" * (-len(data) % 4)
    for i in range(0, len(padded), 4):
        req.append_int32(int.from_bytes(padded[i:i + 4], "little"))


def read_bytes(r):
    # python3-gbinder's read_byte_array fails on an empty array
    n = r.read_int32()[1]
    if n <= 0:
        return b""
    out = b"".join(r.read_uint32()[1].to_bytes(4, "little") for _ in range((n + 3) // 4))
    return out[:n]


def padded_len(data):
    return 4 + len(data) + (-len(data) % 4)


def main():
    sm = gbinder.ServiceManager("/dev/binder")
    deadline = time.monotonic() + WAIT_S
    remote = None
    while remote is None:
        remote, _ = sm.get_service_sync(IFACE + "/default")
        if remote is None:
            if time.monotonic() > deadline:
                sys.exit("%s/default did not appear in %d s" % (IFACE, WAIT_S))
            time.sleep(1)

    participants = {}
    params = []
    for inst in INSTANCES:
        remote, _ = sm.get_service_sync(IFACE + "/" + inst)
        if remote is None:
            log("%s: not registered, left out" % inst)
            continue
        client = gbinder.Client(remote, IFACE)
        reply, status = client.transact_sync_reply(TX_GET_PARAMETERS, client.new_request())
        if reply is None:
            log("%s: getSharedSecretParameters failed (status %s), left out" % (inst, status))
            continue
        r = reply.init_reader()
        exception = r.read_int32()[1]
        if exception != 0:
            log("%s: getSharedSecretParameters exception %d, left out" % (inst, exception))
            continue
        r.read_int32()                      # non-null marker
        r.read_int32()                      # parcelable size
        seed, nonce = read_bytes(r), read_bytes(r)
        participants[inst] = client
        params.append((seed, nonce))
    if not participants:
        sys.exit("no instance answered")

    params.sort()
    checks = {}
    for inst, client in participants.items():
        req = client.new_request()
        req.append_int32(len(params))
        for seed, nonce in params:
            req.append_int32(1)             # non-null
            req.append_int32(4 + padded_len(seed) + padded_len(nonce))
            append_bytes(req, seed)
            append_bytes(req, nonce)
        reply, status = client.transact_sync_reply(TX_COMPUTE, req)
        r = reply.init_reader() if reply is not None else None
        exception = r.read_int32()[1] if r is not None else None
        if exception != 0:
            sys.exit("%s: computeSharedSecret failed (status %s, exception %s)" % (inst, status, exception))
        checks[inst] = read_bytes(r)
    if len(set(checks.values())) != 1:
        sys.exit("the instances disagree: %s" % {k: v.hex() for k, v in checks.items()})
    log("shared secret agreed by %s (check %s)" % (", ".join(checks), next(iter(checks.values())).hex()[:16]))


if __name__ == "__main__":
    main()
