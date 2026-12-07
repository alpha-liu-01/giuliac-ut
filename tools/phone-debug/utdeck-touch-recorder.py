#!/usr/bin/env python3
"""A stand-in for UTDeck's input helper's touch socket, to test xwayland-0007 (UTDeck's P16;
2026-12-06).

With xwayland-0007, Lomiri's Xwayland sends a finger on one of UTDeck's touch controls to UTDeck's
input helper instead of the X client, through fixed names in $XDG_RUNTIME_DIR/utdeck-input/: the
datagram socket "touch", "touch.on" (the controls are on), "touch.layout" and "menu.hold" (UTDeck's
in-game menu holds the input). This takes the helper's place without a game: it binds the socket,
writes UTDeck's default layout (tools/ut-probe/touch-default.layout in UTDeck, copied below) and
the marker for MODE, and prints every datagram Xwayland sends, with the down's position as
fractions of the picture. Run as phablet, next to an X11 test client (x11-screen-probe.py
--window, x11-mode-test.py, x11-present-scale-test.py), which prints the taps the client gets:

  ssh ... 'python3 -I - on 40' < tools/phone-debug/utdeck-touch-recorder.py     # controls on
  ssh ... 'python3 -I - off 40' < tools/phone-debug/utdeck-touch-recorder.py    # off: "s", menu
  ssh ... 'python3 -I - hold 40' < tools/phone-debug/utdeck-touch-recorder.py   # the menu holds

MODE on: touch.on present; off: no marker; hold: menu.hold present. It stops after SECONDS
(default 30) and removes what it made. If UTDeck's helper is running (the socket or a marker is
there already) it stops without touching anything. A touch.layout already there is put back at the
end. Everything is in /run/user (memory); nothing else on the phone changes.
"""
import os
import socket
import sys
import time

LAYOUT = """\
# UTDeck's default touch layout (tools/ut-probe/touch-default.layout), for xwayland-0007's test
lt    pill   0.090 0.100 0.090 LT
lb    pill   0.190 0.100 0.090 LB
rb    pill   0.810 0.100 0.090 RB
rt    pill   0.910 0.100 0.090 RT
menu  round  0.500 0.090 0.085 =
back  pill   0.430 0.210 0.075 BACK
start pill   0.570 0.210 0.075 START
y     round  0.860 0.420 0.130 Y
x     round  0.800 0.560 0.130 X
b     round  0.920 0.560 0.130 B
a     round  0.860 0.700 0.130 A
dpad  dpad   0.100 0.500 0.260
ls    stick  0.220 0.790 0.280
rs    stick  0.680 0.800 0.240
"""

argv = sys.argv[1:]
mode = argv[0] if argv else "on"
seconds = float(argv[1]) if len(argv) > 1 else 30.0
if mode not in ("on", "off", "hold"):
    sys.exit("MODE is on, off or hold")

run = os.environ.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid()
d = os.path.join(run, "utdeck-input")
sock_path, on_path = os.path.join(d, "touch"), os.path.join(d, "touch.on")
layout_path, hold_path = os.path.join(d, "touch.layout"), os.path.join(d, "menu.hold")
for p in (sock_path, on_path, hold_path):
    if os.path.lexists(p):
        sys.exit("%s exists: UTDeck's helper may be running; nothing changed" % p)

made_dir = not os.path.isdir(d)
os.makedirs(d, exist_ok=True)
old_layout = open(layout_path).read() if os.path.exists(layout_path) else None
made = []
s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
try:
    s.bind(sock_path)
    made.append(sock_path)
    with open(layout_path, "w") as f:
        f.write(LAYOUT)
    if mode == "on":
        open(on_path, "w").close()
        made.append(on_path)
    elif mode == "hold":
        open(hold_path, "w").close()
        made.append(hold_path)
    s.settimeout(0.2)
    start = time.time()
    print("recording for %g s, controls %s (%s)" % (seconds, mode, d), flush=True)
    while time.time() - start < seconds:
        try:
            msg = s.recv(512).decode(errors="replace")
        except socket.timeout:
            continue
        w = msg.split()
        extra = ""
        if w[:1] == ["d"] and len(w) == 7:
            x, y, pw, ph = (float(v) for v in w[3:7])
            extra = "   (%.3f, %.3f of the picture)" % (x / pw, y / ph) if pw > 0 and ph > 0 else ""
        print("%6.1f s %s%s" % (time.time() - start, msg, extra), flush=True)
finally:
    s.close()
    for p in made:
        try:
            os.unlink(p)
        except FileNotFoundError:
            pass
    if old_layout is None:
        try:
            os.unlink(layout_path)
        except FileNotFoundError:
            pass
    else:
        with open(layout_path, "w") as f:
            f.write(old_layout)
    if made_dir:
        try:
            os.rmdir(d)
        except OSError:
            pass
    print("done; the files it made are gone", flush=True)
