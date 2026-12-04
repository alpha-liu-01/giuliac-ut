#!/usr/bin/env python3
"""MTP from the computer's side (docs/stage4-hardware.md, item 18; 2026-12-04), through the
computer's own libmtp (libmtp.so.9) with ctypes, so no MTP tools need to be installed.

Finds the phone, lists its storage and top folders, then in Documents: sends a test file of SIZE MiB
(the phone writes it with MTP_RECEIVE_FILE), reads it back (MTP_SEND_FILE), compares the two, and
deletes it. The phone must be unlocked: mtp-server offers no storage while it is locked.

  python3 -I tools/phone-debug/mtp-host-test.py [SIZE_MIB]   (default 64)
"""
import ctypes as C
import hashlib
import os
import sys
import tempfile
import time

mtp = C.CDLL("libmtp.so.9")
u8, u16, u32, u64, vp, cp = C.c_uint8, C.c_uint16, C.c_uint32, C.c_uint64, C.c_void_p, C.c_char_p


class DeviceEntry(C.Structure):
    _fields_ = [("vendor", cp), ("vendor_id", u16), ("product", cp), ("product_id", u16),
                ("device_flags", u32)]


class RawDevice(C.Structure):
    _fields_ = [("device_entry", DeviceEntry), ("bus_location", u32), ("devnum", u8)]


class Storage(C.Structure):
    pass


Storage._fields_ = [("id", u32), ("StorageType", u16), ("FilesystemType", u16),
                    ("AccessCapability", u16), ("MaxCapacity", u64), ("FreeSpaceInBytes", u64),
                    ("FreeSpaceInObjects", u64), ("StorageDescription", cp),
                    ("VolumeIdentifier", cp), ("next", C.POINTER(Storage)),
                    ("prev", C.POINTER(Storage))]


class Device(C.Structure):
    # Only the leading fields of LIBMTP_mtpdevice_t, up to the storage list
    _fields_ = [("object_bitsize", u8), ("params", vp), ("usbinfo", vp),
                ("storage", C.POINTER(Storage))]


class File(C.Structure):
    pass


File._fields_ = [("item_id", u32), ("parent_id", u32), ("storage_id", u32), ("filename", cp),
                 ("filesize", u64), ("modificationdate", C.c_long), ("filetype", C.c_int),
                 ("next", C.POINTER(File))]


def proto(name, res, *args):
    f = getattr(mtp, name)
    f.restype, f.argtypes = res, list(args)
    return f


init = proto("LIBMTP_Init", None)
detect = proto("LIBMTP_Detect_Raw_Devices", C.c_int, C.POINTER(C.POINTER(RawDevice)),
               C.POINTER(C.c_int))
open_raw = proto("LIBMTP_Open_Raw_Device_Uncached", C.POINTER(Device), C.POINTER(RawDevice))
release = proto("LIBMTP_Release_Device", None, C.POINTER(Device))
friendly = proto("LIBMTP_Get_Friendlyname", vp, C.POINTER(Device))
model = proto("LIBMTP_Get_Modelname", vp, C.POINTER(Device))
get_storage = proto("LIBMTP_Get_Storage", C.c_int, C.POINTER(Device), C.c_int)
list_dir = proto("LIBMTP_Get_Files_And_Folders", C.POINTER(File), C.POINTER(Device), u32, u32)
destroy_file = proto("LIBMTP_destroy_file_t", None, C.POINTER(File))
send = proto("LIBMTP_Send_File_From_File", C.c_int, C.POINTER(Device), cp, C.POINTER(File), vp, vp)
get = proto("LIBMTP_Get_File_To_File", C.c_int, C.POINTER(Device), u32, cp, vp, vp)
delete = proto("LIBMTP_Delete_Object", C.c_int, C.POINTER(Device), u32)
dump_errors = proto("LIBMTP_Dump_Errorstack", None, C.POINTER(Device))
clear_errors = proto("LIBMTP_Clear_Errorstack", None, C.POINTER(Device))
filetype_desc = proto("LIBMTP_Get_Filetype_Description", cp, C.c_int)
libc = C.CDLL(None)
libc.free.argtypes = [vp]


def text(ptr):
    if not ptr:
        return ""
    s = C.string_at(ptr).decode(errors="replace")
    libc.free(ptr)
    return s


def children(dev, storage_id, parent):
    out, f = [], list_dir(dev, storage_id, parent)
    while f:
        nxt = f.contents.next
        out.append((f.contents.item_id, f.contents.filename.decode(errors="replace"),
                    f.contents.filetype, f.contents.filesize))
        destroy_file(f)
        f = nxt
    return out


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


size_mib = int(sys.argv[1]) if len(sys.argv) > 1 else 64
init()
# libmtp fills in its file type names in LIBMTP_Init(): before it, every type reads "Unknown"
# (and type 0 is a folder)
unknown = next(i for i in range(1, 64) if filetype_desc(i) == b"Unknown filetype")
raw, n = C.POINTER(RawDevice)(), C.c_int()
if detect(C.byref(raw), C.byref(n)) != 0 or n.value == 0:
    sys.exit("no MTP device found (is the phone in MTP mode, and the cable in?)")
r = raw[0]
print(f"found {r.device_entry.vendor_id:04x}:{r.device_entry.product_id:04x} on bus {r.bus_location} "
      f"device {r.devnum}")
dev = open_raw(C.byref(r))
if not dev:
    sys.exit("could not open it (permissions, or another program has it: a file manager?)")
try:
    print(f"model '{text(model(dev))}', name '{text(friendly(dev))}'")
    get_storage(dev, 0)
    st = dev.contents.storage
    if not st:
        sys.exit("no storage: unlock the phone (mtp-server offers none while it is locked), then run again")
    s = st.contents
    print(f"storage 0x{s.id:08x} '{(s.StorageDescription or b'').decode()}': "
          f"{s.FreeSpaceInBytes / 2**30:.1f} of {s.MaxCapacity / 2**30:.1f} GiB free")
    top = children(dev, s.id, 0xFFFFFFFF)
    print("top folders: " + ", ".join(name for _, name, _, _ in top))
    docs = next((i for i, name, t, _ in top if name == "Documents" and t == 0), None)
    if docs is None:
        sys.exit("no Documents folder")

    with tempfile.TemporaryDirectory() as tmp:
        src, back = os.path.join(tmp, "out.bin"), os.path.join(tmp, "back.bin")
        with open(src, "wb") as fh:
            for _ in range(size_mib):
                fh.write(os.urandom(1 << 20))
        want = sha(src)
        f = File(item_id=0, parent_id=docs, storage_id=s.id, filename=b"giuliac-mtp-test.bin",
                 filesize=size_mib << 20, modificationdate=int(time.time()), filetype=unknown)
        t0 = time.monotonic()
        if send(dev, src.encode(), C.byref(f), None, None) != 0:
            dump_errors(dev)
            sys.exit("sending failed")
        t1 = time.monotonic()
        print(f"sent {size_mib} MiB to Documents in {t1 - t0:.2f} s ({size_mib / (t1 - t0):.0f} MiB/s), "
              f"object 0x{f.item_id:08x}")
        try:
            listed = [x for x in children(dev, s.id, docs) if x[1] == "giuliac-mtp-test.bin"]
            print(f"listed in Documents: {bool(listed)}, size {listed[0][3] if listed else '?'}")
            t0 = time.monotonic()
            if get(dev, f.item_id, back.encode(), None, None) != 0:
                dump_errors(dev)
                sys.exit("reading it back failed")
            t1 = time.monotonic()
            print(f"read back in {t1 - t0:.2f} s ({size_mib / (t1 - t0):.0f} MiB/s)")
            same = sha(back) == want
            print(f"contents {'identical' if same else 'DIFFERENT'} (SHA-256 {want[:16]}...)")
        finally:
            ok = delete(dev, f.item_id) == 0
            print(f"test file deleted from the phone: {ok}")
            clear_errors(dev)
    sys.exit(0 if same else 1)
finally:
    release(dev)
