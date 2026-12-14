#!/usr/bin/env python3
"""Runs the real send path against a fake hub on a pseudo terminal. Run core/build.sh first."""
import os, pty, subprocess, tempfile, threading, tty, shutil

BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".build", "anker-display")


def run(images):
    master, slave = pty.openpty()
    tty.setraw(slave)
    seen = []

    def hub():
        buf, size, got = b"", 0, b""
        while True:
            try:
                buf += os.read(master, 4096)
            except OSError:
                return
            while len(buf) >= 2:
                op = buf[1]
                assert buf[0] == 2, buf[:8].hex()
                n = {0x1C: 2, 0x1A: 4, 0x19: 4, 0x1F: 3, 0x20: 32}.get(op) or 6 + min(55, size - len(got))
                if len(buf) < n:
                    break
                frame, buf = buf[:n], buf[n:]
                seen.append(op)
                if op == 0x1C:
                    os.write(master, bytes([10, 0x1C, 1, images + (0x21 in seen), 0, 0, 0, 60]))
                elif op == 0x20:
                    size, got = int.from_bytes(frame[8:12], "big"), b""
                    os.write(master, bytes([10, 0x20, 0]))
                elif op == 0x21:
                    got += frame[6:]
                    if len(got) == size:
                        assert got[:2] == b"\xff\xd8" and got[-2:] == b"\xff\xd9"
                        os.write(master, bytes([10, 0x21, 0x10]))

    threading.Thread(target=hub, daemon=True).start()
    home = tempfile.mkdtemp()
    env = dict(os.environ, ANKER_PORT=os.ttyname(slave), ANKER_STATE_DIR=os.path.relpath(home, os.path.expanduser("~")))
    send = lambda: subprocess.run([BIN, "send", "Test", "hello"], env=env, capture_output=True, text=True, timeout=60)
    first, second = send(), send()
    shutil.rmtree(home)
    return first, second, seen


first, second, seen = run(images=0)
assert first.returncode == 0 and "sent" in first.stdout, first
assert "unchanged" in second.stdout, second
# the unchanged second send only asks for the image count
assert seen[0] == 0x1C and seen[1] == 0x20 and seen[-3:] == [0x19, 0x1F, 0x1C] and set(seen[2:-3]) == {0x21}, seen[:5]

first, _, seen = run(images=8)
assert first.returncode == 1 and "slots are used" in first.stderr and set(seen) == {0x1C}, (first, seen)
print("fake hub ok")
