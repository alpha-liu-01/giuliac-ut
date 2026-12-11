#!/usr/bin/python3
# python-gbinder checks on Waydroid's binder (W8): two processes, a test service and a client.
#   gbtest.py client CHECK...    CHECK: registration ints nulls death dropped
# The client starts the service itself (gbtest.py service), as a child process.
import gc, os, signal, subprocess, sys, time
import gbinder
from gi.repository import GLib

DEVICE, SM, RPC = "/dev/anbox-binder", "aidl6", "aidl3"
NAME = "giuliac.gbtest"
IFACE = "giuliac.IGbTest"
ECHO, DROP = 1, 2   # first transaction codes (FIRST_CALL_TRANSACTION is 1)

def out(*a):
    print(*a, flush=True)

def service():
    sm = gbinder.ServiceManager(DEVICE, SM, RPC)
    state = {}
    def handler(req, code, flags):
        rd = req.init_reader()
        if code == ECHO:
            _, i32 = rd.read_int32()
            _, i64 = rd.read_int64()
            obj = rd.read_object()
            reply = state["local"].new_reply()
            reply.append_int32(i32 & 0xffffffff)
            reply.append_int64(i64 & 0xffffffffffffffff)
            reply.append_int32(0 if obj is None else 1)
            return reply, 0
        if code == DROP:
            # forget the Python object while the service manager still holds the binder
            # (issue #22's situation); the next transaction then reaches a dead callback
            local = state.pop("local")
            reply = local.new_reply()
            reply.append_int32(1)
            del local
            gc.collect()
            # allocate to reuse the freed memory
            state["junk"] = [gbinder.ServiceManager(DEVICE, SM, RPC) for _ in range(50)]
            return reply, 0
        return None, -1
    state["local"] = sm.new_local_object(IFACE, handler)
    status = sm.add_service_sync(NAME, state["local"])
    out("service: registered, status", status)
    GLib.MainLoop().run()

def client(checks):
    sm = gbinder.ServiceManager(DEVICE, SM, RPC)
    loop = GLib.MainLoop()
    result = {}
    child = None

    def start_service():
        nonlocal child
        child = subprocess.Popen([sys.executable, os.path.abspath(__file__), "service"])

    if "registration" in checks:
        def on_registered(name):
            out("registration: handler called for", name)
            result["registered"] = True
            loop.quit()
        try:
            hid = sm.add_registration_handler(NAME, on_registered)
            out("registration: handler id", hid)
        except Exception as e:
            out("registration: FAILED to add:", type(e).__name__, e)
            hid = None
        start_service()
        if hid:
            GLib.timeout_add_seconds(5, loop.quit)
            loop.run()
            sm.remove_handler(hid)
        out("registration:", "PASS" if result.get("registered") else "FAIL")
    else:
        start_service()
    for _ in range(50):
        remote, status = sm.get_service_sync(NAME)
        if remote is not None:
            break
        time.sleep(0.1)
    client = gbinder.Client(remote, IFACE)

    if "ints" in checks or "nulls" in checks:
        req = client.new_request()
        try:
            req.append_int32(-7 if "ints" in checks else 7)
            req.append_int64(-5 if "ints" in checks else 5)
        except Exception as e:
            out("ints: FAILED to write:", type(e).__name__, e)
            req = client.new_request()
            req.append_int32(7)
            req.append_int64(5)
        if "nulls" in checks:
            out("nulls: writing a null object")
            req.append_local_object(None)
        else:
            req.append_local_object(sm.new_local_object(IFACE, lambda r, c, f: (None, 0)))
        reply, status = client.transact_sync_reply(ECHO, req)
        rd = reply.init_reader()
        _, i32 = rd.read_int32()
        _, i64 = rd.read_int64()
        _, has_obj = rd.read_int32()
        out("echo: status %d, int32 %d, int64 %d, object %s" % (status, i32, i64, "present" if has_obj else "null"))
        if "ints" in checks:
            out("ints:", "PASS" if (i32, i64) == (-7, -5) else "FAIL")
        if "nulls" in checks:
            out("nulls:", "PASS" if status == 0 and not has_obj else "FAIL")

    if "dropped" in checks:
        reply, status = client.transact_sync_reply(DROP, client.new_request())
        out("dropped: the service let go of its object, status", status)
        reply, status = client.transact_sync_reply(ECHO, client.new_request())
        time.sleep(0.5)
        alive = child.poll() is None
        out("dropped: transaction afterwards, status %d; service %s" % (status, "alive" if alive else "exited with %s" % child.returncode))
        out("dropped:", "PASS" if alive and status != 0 else "FAIL")

    if "death" in checks:
        died = {}
        def on_death(*a):
            out("death: handler called")
            died["yes"] = True
            loop.quit()
        # a RemoteObject the caller keeps no reference to
        other, _ = sm.get_service_sync(NAME)
        other.add_death_handler(on_death)
        del other
        gc.collect()
        junk = [gbinder.Client(remote, IFACE) for _ in range(50)]
        if child.poll() is None:
            child.send_signal(signal.SIGKILL)
        GLib.timeout_add_seconds(5, loop.quit)
        loop.run()
        out("death:", "PASS" if died.get("yes") else "FAIL")

    if child.poll() is None:
        child.send_signal(signal.SIGKILL)
        child.wait()

if __name__ == "__main__":
    if sys.argv[1] == "service":
        service()
    else:
        client(sys.argv[2:])
