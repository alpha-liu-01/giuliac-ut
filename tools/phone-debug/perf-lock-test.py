#!/usr/bin/env python3
"""The perf lock of the Performance1 service, held for a long time (docs/stage3-display-performance.md,
item 12; UTDeck's port item P1, its second follow-up). The vendor's perf HAL runs in Android's container
and drops a lock whose client pid does not exist there; the service passes a keeper process inside the
container. This reads /proc/sys/walt/sched_fmax_cap every second while a lock is held, with the
service's own code (its file given as SERVICE). As root, with the service not running:

    python3 -I perf-lock-test.py SERVICE keeper [SECONDS]   a lock for the keeper, released after SECONDS (90)
    python3 -I perf-lock-test.py SERVICE crash [SECONDS]    a lock for the keeper, the keeper ended with no
                                                            release; read until the caps are back (60)
    python3 -I perf-lock-test.py SERVICE own [SECONDS]      a lock for this process's own pid, as before the
                                                            fix (30)
"""
import importlib.util
import os
import sys
import time

CAP = "/proc/sys/walt/sched_fmax_cap"


def caps():
    with open(CAP) as f:
        return " ".join(f.read().split())


def main():
    spec = importlib.util.spec_from_file_location("perfservice", sys.argv[1])
    svc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(svc)
    mode = sys.argv[2]
    secs = float(sys.argv[3]) if len(sys.argv) > 3 else {"keeper": 90, "crash": 60, "own": 30}[mode]
    vendor = caps()
    print("before: %s" % vendor, flush=True)
    hal = svc.PerfHal()
    keeper = None
    if mode == "own":
        client = os.getpid()
    else:
        keeper = svc.Keeper()
        client = keeper.pid
    handle = hal.lift_caps(client)
    t0 = time.monotonic()
    print("perf lock %d, client %d (%s)" % (handle, client, mode), flush=True)
    if mode == "crash":
        time.sleep(3)
        print("%5.1f s: %s; the keeper ended, no release" % (time.monotonic() - t0, caps()), flush=True)
        keeper.stop()
        keeper = None
    last = None
    try:
        while time.monotonic() - t0 < secs:
            now = caps()
            if now != last:
                print("%5.1f s: %s" % (time.monotonic() - t0, now), flush=True)
                last = now
            if mode == "crash" and now == vendor:
                break
            time.sleep(1)
        print("%5.1f s: %s (end of reading)" % (time.monotonic() - t0, caps()), flush=True)
    finally:
        try:
            hal.release(handle, client)
            print("released lock %d" % handle, flush=True)
        except Exception as e:
            print("release of lock %d: %s" % (handle, e), flush=True)
        if keeper:
            keeper.stop()
        time.sleep(1)
        print("after: %s" % caps(), flush=True)


if __name__ == "__main__":
    main()
