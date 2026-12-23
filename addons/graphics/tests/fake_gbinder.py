"""A stand-in for python3-gbinder: a composer with Qualcomm's display config service, as /tmp/fake.json says.
It reads what is sent as strictly as the real one, and answers in the same layout."""
import json
import os
import struct
import time
import weakref

CONF, ACTIVE, LOG, DEAD = "/tmp/fake.json", "/tmp/fake.active", "/tmp/fake.log", "/tmp/fake.dead"
AIDL, HIDL = "vendor.qti.hardware.display.config.IDisplayConfig", "vendor.display.config@2.0::IDisplayConfig"


def conf():
    with open(CONF) as f:
        return json.load(f)


def active():
    with open(ACTIVE) as f:
        return int(f.read())


def note(text):
    with open(LOG, "a") as f:
        f.write(text + "\n")


def set_active(i):
    note("set %d" % i)
    if not conf().get("stuck"):
        with open(ACTIVE, "w") as f:
            f.write(str(i))


class Reader:
    def __init__(self, reply):
        self.items = list(reply.items)
        self.reply = weakref.ref(reply)

    def _next(self, kind):
        # The real one does not keep the reply, and then reads freed memory (Nothing Phone (1), 2026-12-23)
        assert self.reply() is not None, "read after the reply was freed"
        if not self.items or self.items[0][0] != kind:
            return False, 0
        return True, self.items.pop(0)[1]

    def read_int32(self):
        return self._next("i32")

    def read_uint64(self):
        return self._next("u64")

    def read_hidl_vec(self):
        ok, data = self._next("vec")
        if not ok or not data:
            raise ValueError("invalid shape")
        return memoryview(data)


class Reply:
    def __init__(self, *items):
        self.items = items

    def init_reader(self):
        return Reader(self)


class Request:
    def __init__(self):
        self.items = []

    def init_writer(self):
        return self

    def append_int32(self, v):
        self.items.append(("i32", v))

    def append_int64(self, v):
        self.items.append(("i64", v))

    def append_hidl_string(self, v):
        self.items.append(("str", v))

    def append_local_object(self, v):
        assert v is not None
        self.items.append(("obj", v))

    def append_hidl_vec(self, data=None, count=0, size=0):
        assert count * size == len(data or b"")
        self.items.append(("vec", bytes(data or b"")))


class Remote:
    def add_death_handler(self, fn):
        from gi.repository import GLib

        def look():
            if os.path.exists(DEAD):
                fn()
                return False
            return True
        GLib.timeout_add(100, look)


class ServiceManager:
    def __init__(self, dev, sm=None, rpc=None):
        self.kind = {"/dev/binder": "aidl", "/dev/hwbinder": "hidl"}[dev]
        self.way = [sm, rpc]

    def get_service_sync(self, name):
        c = conf().get(self.kind)
        assert name == (AIDL if self.kind == "aidl" else HIDL) + "/default"
        if c and self.way in c.get("hangs", []):
            time.sleep(100)
        if not c or self.kind == "aidl" and self.way not in c["ways"]:
            return None, -1
        return Remote(), 0

    def new_local_object(self, iface, fn):
        assert iface == HIDL + "Callback" and callable(fn)
        return object()


class Client:
    def __init__(self, remote, iface):
        self.iface = iface

    def new_request(self):
        return Request()

    def transact_sync_reply(self, code, req):
        if os.path.exists(DEAD):
            return None, -32
        items = self.aidl(code, req.items) if self.iface == AIDL else self.hidl(code, req.items)
        return Reply(*items), 0

    def aidl(self, code, items):
        c, a = conf()["aidl"], [v for kind, v in items if kind == "i32"]
        assert len(a) == len(items)
        ok = ("i32", 0)
        if code == 11 and not a:
            note("refresh")
            return [("i32", -5)] if c.get("no_refresh") else [ok]
        assert a[1 if code == 7 else 0] == 1                    # the panel
        if code == 4:
            return [ok, ("i32", len(c["modes"]))]
        if code == 5:
            return [ok, ("i32", active())]
        if code == 6:
            set_active(a[1])
            return [ok]
        assert code == 7
        return [ok, ("i32", 1), ("i32", 32)] + [("i32", v) for v in c["modes"][a[0]] + [400, 400, 0, 0]]

    def hidl(self, code, items):
        c, ok = conf()["hidl"], ("i32", 0)
        if code == 1:
            assert [k for k, _ in items] == ["str", "obj"]
            return [ok, ok, ("u64", 77)]
        assert code == 2 and [k for k, _ in items] == ["i64", "i32", "vec", "vec"] and items[0][1] == 77
        op, data = items[1][1], items[2][1]
        out = b""
        if op == 3:
            assert struct.unpack("<i", data) == (1,)
            out = struct.pack("<I", len(c["modes"]))
        elif op == 4:
            assert struct.unpack("<i", data) == (1,)
            out = struct.pack("<I", active())
        elif op == 5:
            dpy, i = struct.unpack("<iI", data)
            assert dpy == 1
            set_active(i)
        elif op == 6:
            i, dpy = struct.unpack("<Ii", data)
            assert dpy == 1
            out = struct.pack("<IIIffi?", *c["modes"][i], 400.0, 400.0, 0, False)
        else:
            assert op == 10 and not data
            note("refresh")
        return [ok, ok, ("vec", out), ("vec", b"")]
