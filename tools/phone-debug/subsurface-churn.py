#!/usr/bin/env python3
"""A window with a window inside it (a subsurface, as Wine's Wayland driver uses), whose pictures change size
all the time and which is destroyed and made again every 25 frames, in SECONDS (default 10). For qtmir's
texture fixes and Mir's warning on every subsurface frame (docs/stage3-display-performance.md, item 11), without
Wine. It speaks the Wayland protocol itself, as the phone has no compiler; its pictures are in shared
memory. Run as phablet in the session: python3 -I subsurface-churn.py [SECONDS]
Nothing on the phone changes. It prints how many pictures it handed over."""
import mmap
import os
import socket
import struct
import sys
import time

sock = socket.socket(socket.AF_UNIX)
sock.connect(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/user/32011"), os.environ.get("WAYLAND_DISPLAY", "wayland-0")))
last, data, names, size = 1, b"", {}, (1080, 1080)
closed = configured = False
waiting = set()
free = []


def new():
    global last
    last += 1
    return last


def send(obj, opcode, *args, fd=None):
    body = b""
    for a in args:
        if isinstance(a, str):
            raw = a.encode() + b"\0"
            body += struct.pack("=I", len(raw)) + raw + b"\0" * (-len(raw) % 4)
        else:
            body += struct.pack("=i" if a < 0 else "=I", a)
    message = struct.pack("=IHH", obj, opcode, 8 + len(body)) + body
    if fd is None:
        sock.sendall(message)
    else:
        socket.send_fds(sock, [message], [fd])


def bind(name):
    i = new()
    send(registry, 0, names[name][0], name, 1, i)
    return i


def read(block=True):
    """Handle what the compositor says"""
    global data, closed, configured, size
    sock.setblocking(block)
    try:
        more = sock.recv(65536)
        if not more:
            sys.exit("the compositor closed the connection")
        data += more
    except BlockingIOError:
        pass
    sock.setblocking(True)
    while len(data) >= 8 and len(data) >= struct.unpack_from("=IHH", data)[2]:
        obj, opcode, n = struct.unpack_from("=IHH", data)
        body, data = data[8:n], data[n:]
        if obj == 1 and opcode == 0:
            sys.exit("protocol error: %r" % body[12:])
        elif obj == registry and opcode == 0:
            n = struct.unpack_from("=I", body, 4)[0]
            names[body[8:8 + n - 1].decode()] = (struct.unpack_from("=I", body)[0],)
        elif obj == wm and opcode == 0:
            send(wm, 3, struct.unpack("=I", body)[0])  # pong
        elif obj == xdg and opcode == 0:
            send(xdg, 4, struct.unpack("=I", body)[0])  # ack_configure
            configured = True
        elif obj == toplevel and opcode == 0:
            w, h = struct.unpack_from("=ii", body)
            size = (w or size[0], h or size[1])
        elif obj == toplevel and opcode == 1:
            closed = True
        elif obj in pictures and opcode == 0:
            free.append(obj)  # wl_buffer.release
        elif obj in waiting:
            waiting.discard(obj)


registry = wm = xdg = toplevel = 0
pictures = {}
registry = new()
send(1, 1, registry)
done = new()
waiting.add(done)
send(1, 0, done)
while done in waiting:
    read()
compositor, subcompositor, shm, wm = map(bind, ("wl_compositor", "wl_subcompositor", "wl_shm", "xdg_wm_base"))
pool, SIZE = new(), 64 << 20
fd = os.memfd_create("pictures")
os.ftruncate(fd, SIZE)
memory = mmap.mmap(fd, SIZE)
send(shm, 0, pool, SIZE, fd=fd)
offset = 0


def picture(w, h, colour):
    global offset
    n = w * h * 4
    if offset + n > SIZE:
        offset = 0
    memory[offset:offset + n] = struct.pack("=I", 0xff000000 | colour) * (w * h)
    i = new()
    send(pool, 0, i, offset, w, h, w * 4, 1)  # XRGB8888
    offset += n
    pictures[i] = True
    return i


def show(surface, w, h, colour):
    b = picture(w, h, colour)
    send(surface, 1, b, 0, 0)
    send(surface, 2, 0, 0, w, h)
    send(surface, 6)


main, xdg, toplevel = new(), new(), new()
send(compositor, 0, main)
send(wm, 2, xdg, main)
send(xdg, 1, toplevel)
send(toplevel, 2, "subsurface churn")
send(toplevel, 3, "subsurface-churn")
send(main, 6)
while not configured:
    read()
show(main, 1080, 1080, 0x204060)
end, frames, made, child = time.time() + float((sys.argv[1:] or ["10"])[0]), 0, 0, 0
while time.time() < end and not closed:
    if frames % 25 == 0:
        if child:
            send(role, 0)
            send(child, 0)
        child, role = new(), new()
        send(compositor, 0, child)
        send(subcompositor, 1, role, child, main)
        send(role, 1, 60, 60)
        send(role, 5)  # desync: its frames go to the screen by themselves
        send(main, 6)
        made += 1
    w, h = 300 + frames * 37 % 600, 300 + frames * 53 % 600
    show(child, w, h, (frames * 0x030507) & 0xffffff)
    if frames % 40 == 20:
        show(main, 1080 - frames % 7 * 16, 1080, 0x204060)
    frames += 1
    time.sleep(1 / 120)
    read(False)
    for b in free:
        send(b, 0)
        pictures.pop(b)
    free.clear()
print("%d pictures in %d inner windows%s" % (frames, made, ", closed by the user" if closed else ""))
