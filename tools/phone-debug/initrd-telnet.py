#!/usr/bin/env python3
"""Run shell commands on the Halium initramfs' telnet debug shell (its "Failed to boot"
USB network, 192.168.2.15:23) and print the output. Usage: initrd-telnet.py 'CMD' ..."""
import socket
import sys
import time

HOST, PORT = "192.168.2.15", 23
END = "__GIULIAC_DONE__"


def strip_telnet(b):
    out, i = bytearray(), 0
    while i < len(b):
        if b[i] == 255 and i + 1 < len(b):  # IAC
            i += 3 if b[i + 1] in (251, 252, 253, 254) else 2
            continue
        out.append(b[i])
        i += 1
    return out.decode("utf-8", "replace")


s = socket.create_connection((HOST, PORT), timeout=10)
time.sleep(1)
s.recv(65536)
for cmd in sys.argv[1:]:
    s.sendall(f"{cmd}; echo {END}\n".encode())
    buf, t0 = b"", time.time()
    while END.encode() + b"\r\n" not in buf and END.encode() + b"\n" not in buf and time.time() - t0 < 60:
        try:
            buf += s.recv(65536)
        except socket.timeout:
            break
    text = strip_telnet(buf)
    text = text.split(END)[0] if text.count(END) < 2 else text.rsplit(END, 1)[0]
    lines = text.replace("\r", "").split("\n")
    print("\n".join(lines[1:]).rstrip())
    print("-----")
s.close()
