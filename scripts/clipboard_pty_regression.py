#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Run inside foreground NativeTerm with Python 3. Overwrites clipboard with
a test marker. Optional argument: an already-authorized SSH user@host."""
import os
import pty
import select
import stat
import subprocess
import sys
import time

def check(condition, name):
    if not condition:
        raise AssertionError(name)
    print(name + ": PASS", flush=True)

def readiness(fd, mask):
    p = select.poll()
    p.register(fd, mask)
    check(any(f == fd and m & mask for f, m in p.poll(1000)),
          "poll " + str(mask))
    r, w, _ = select.select([fd] if mask == select.POLLIN else [],
                            [fd] if mask == select.POLLOUT else [], [], 1)
    check(fd in r + w, "select " + str(mask))
    with select.epoll() as ep:
        ep.register(fd, mask)
        check(any(f == fd and m & mask for f, m in ep.poll(1)),
              "epoll " + str(mask))

marker = b"NT_CLIPBOARD_REGRESSION\n"
fd = os.open("/dev/clipboard", os.O_WRONLY | os.O_NONBLOCK)
try:
    readiness(fd, select.POLLOUT)
    copy = os.dup(fd)
    try:
        readiness(copy, select.POLLOUT)
        check(os.write(copy, marker) == len(marker), "dup write")
    finally:
        os.close(copy)
finally:
    os.close(fd)

# Clipboard publication on the iOS main queue is asynchronous.
deadline = time.monotonic() + 5
while True:
    try:
        fd = os.open("/dev/clipboard", os.O_RDONLY | os.O_NONBLOCK)
        try:
            data = os.read(fd, 4096)
            if data == marker:
                readiness(fd, select.POLLIN)
                check(os.read(fd, 1) == b"", "read EOF")
                break
        finally:
            os.close(fd)
    except PermissionError:
        pass
    if time.monotonic() >= deadline:
        raise AssertionError("clipboard publication")
    time.sleep(0.1)
check(True, "clipboard round trip")

check(stat.S_ISCHR(os.stat("/dev/ptmx").st_mode), "ptmx node")
for _ in range(20):
    master, slave = pty.openpty()
    try:
        check(os.isatty(slave), "guest PTY")
    finally:
        os.close(slave)
        os.close(master)

if len(sys.argv) > 1:
    host = sys.argv[1]
    args = ["ssh", "-nT", "-o", "BatchMode=yes", "-o",
            "ConnectTimeout=5", host, "printf 'NT_SSH_OK\\n'"]
    with open("/dev/clipboard", "wb", buffering=0) as out:
        subprocess.run(args, stdout=out, timeout=10, check=True)
    check(True, "SSH direct clipboard")
    subprocess.run(["timeout", "-k", "2", "10", "sh", "-c",
                    'set -o pipefail; "$@" | tee /dev/clipboard', "sh", *args],
                   timeout=15, check=True)
    check(True, "SSH tee clipboard")
print("REGRESSION PASS")
