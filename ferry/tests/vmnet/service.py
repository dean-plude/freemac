#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in for freemac-vmnet, for tests/vmnet/vmnet.c (freemac 1.319): it
# answers on the socket it's given as freemac-vmnet does, but hands over
# one end of a datagram socket pair in place of a tap device, and on the
# other end answers each frame the program writes ("echo: " and its
# payload, back to the sender, with a bridged program's "mac" line when it
# has told one), so the test sees both arrive.
import array, os, socket, sys, threading

path = sys.argv[1]


def answer(conn):
    f = conn.makefile("r")
    words = f.readline().split()
    if not words:
        return
    if words[0] == "list":
        conn.sendall(b"list eth9 enp1s0\n")
        return
    if words[0] == "bridged" and words[1:] != ["eth9"]:
        conn.sendall(("error there is no network connection named %s\n" % " ".join(words[1:])).encode())
        return
    ours, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_DGRAM)
    line = "ok fake0 1500 192.168.64.2 192.168.64.254 255.255.255.0\n" if words[0] != "bridged" else "ok fake1 1500\n"
    conn.sendmsg([line.encode()], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [theirs.fileno()]))])
    theirs.close()

    # each frame answered; a bridged program tells its machine's address
    # before that machine's first frame, so it is read with the frame
    conn.setblocking(False)
    told = b""
    while True:
        try:
            frame = ours.recv(2048)
        except OSError:
            return
        if not frame:
            return
        try:
            told += conn.recv(256)
        except BlockingIOError:
            pass
        note = b" (" + told.strip() + b")" if told.strip() else b""
        ours.send(frame[6:12] + frame[0:6] + frame[12:14] + b"echo: " + frame[14:] + note)


s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
try:
    os.unlink(path)
except FileNotFoundError:
    pass
s.bind(path)
s.listen(8)
print("ready", flush=True)
while True:
    c, _ = s.accept()
    threading.Thread(target=answer, args=(c,), daemon=True).start()
