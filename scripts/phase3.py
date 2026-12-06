#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Verify persistent guest state and socket trace evidence from the terminal UI test."""

from pathlib import Path
import re
import sys


def load_launch(guest, marker):
    matches = []
    for launch in guest.iterdir():
        data = b"\n".join(file.read_bytes().replace(b"\r\n", b"\n") for file in launch.rglob("*.pty"))
        if b"\n" + marker + b"\n" in data:
            matches.append((launch, data))
    if len(matches) != 1:
        raise ValueError(f"expected one launch with {marker.decode()}, found {len(matches)}")
    return matches[0]


def socket_trace(launch):
    trace = (launch / "guest-syscalls.log").read_bytes()
    calls = list(re.finditer(rb"\[sc\] \d+\.\d+ pid=(\d+) n=(\d+)\(([\da-f]+),[\da-f,]+\)", trace))
    if not calls:
        raise ValueError(f"no guest syscall records in {launch.name}")
    # These AArch64 syscall numbers are the socket entries in ios-linuxkit's pinned table.
    internet_sockets = 0
    unused_sockets = 0
    outbound_operations = 0
    for index, call in enumerate(calls):
        pid, number, argument = call.groups()
        if int(number) in {203, 206, 211, 269}:
            outbound_operations += 1
        if number != b"198" or int(argument, 16) not in {2, 10}:
            continue
        internet_sockets += 1
        result = re.match(rb" = 0x([\da-f]+)", trace[call.end():call.end() + 24])
        if result is None:
            continue
        descriptor = int(result[1], 16)
        if descriptor >= 1 << 63:
            unused_sockets += 1  # The socket call returned a negative errno.
            continue
        next_call = next((candidate for candidate in calls[index + 1:] if candidate[1] == pid), None)
        if next_call is not None and next_call[2] == b"57" and int(next_call[3], 16) == descriptor:
            if trace[next_call.end():next_call.end() + 7] == b" = 0x0\n":
                unused_sockets += 1
    return len(calls), internet_sockets, unused_sockets, outbound_operations


def verify(evidence):
    guest = evidence / "guest"
    installed, first_pty = load_launch(guest, b"NT_P3_FRESH")
    resumed, offline_pty = load_launch(guest, b"NT_P3_OFFLINE_TOOLS")
    canary, _ = load_launch(guest, b"NT_P3_TRACE_CONTROL")

    for marker in (b"NT_P3_SHARED", b"NT_P3_VFS_BOUNDARY", b"NT_P3_VFS", b"NT_P3_APK_EXIT 0", b"NT_P3_PIP_EXIT 0"):
        if b"\n" + marker + b"\n" not in first_pty:
            raise ValueError(f"missing terminal result {marker.decode()}")
    for manager in (b"APK", b"PIP"):
        if not re.search(rb"(?m)^NT_P3_" + manager + rb"_ERROR [1-9]\d*$", first_pty):
            raise ValueError(f"missing nonzero package error from {manager.decode()}")
    compatibility_errors = []
    if re.findall(rb"(?m)^NT_P3_CASE (\w+)$", first_pty) != [b"separate"]:
        compatibility_errors.append("case-sensitive VFS assertions did not pass")
    for name, counts in ((b"FILE", (32, 32, 4096)), (b"LAZY", (262144, 0, 8))):
        pattern = rb"(?m)^NT_P3_SMAPS_" + name + rb" ([0-9a-f]+) (\d+) (\d+) (\d+)$"
        records = re.findall(pattern, first_pty)
        if len(records) != 1 or int(records[0][0], 16) % 4096 or tuple(map(int, records[0][1:])) != counts:
            compatibility_errors.append(f"controlled smaps {name.decode()} mapping did not match expected values")
    if compatibility_errors:
        raise ValueError(", ".join(compatibility_errors))
    print("PASS: smaps file (32 KiB resident) and lazy mapping (256 MiB, 0 to 8 KiB resident)")

    tool_markers = (b"NT_P3_RESTORED", b"NT_P3_CASE_RESTORED", b"NT_P3_PYTHON 3.10", b"NT_P3_LUA\tLua 5.4", b"NT_P3_CURL",
                    b"NT_P3_GIT", b"NT_P3_SSH", b"NT_P3_NANO_EXIT 0")
    for marker in tool_markers:
        if b"\n" + marker + b"\n" not in offline_pty:
            raise ValueError(f"missing post-restart result {marker.decode()}")
    print(f"PASS: first launch, two shared terminals, and a separate resumed process ({installed.name} → {resumed.name})")
    print("PASS: apk and pip installation and nonzero failure, persisted tools and document checksums")
    print("PASS: exact case lookup, separate inodes, rename, hardlink and restart")

    sampled, inet, _, outbound = socket_trace(canary)
    if inet < 1 or outbound < 1:
        raise ValueError("the loopback positive control did not produce Internet socket and outbound trace records")
    print(f"PASS: loopback positive control ({sampled} records, {inet} Internet sockets, {outbound} connect/send calls)")
    sampled, inet, unused, outbound = socket_trace(resumed)
    if inet != unused or outbound:
        raise ValueError(f"offline tool run: {inet - unused} used or unverified Internet sockets, {outbound} connect/send calls")
    print(f"PASS: offline tool run ({sampled} records, unused Internet sockets: {unused}, zero connect/send calls)")


if __name__ == "__main__":
    try:
        verify(Path(sys.argv[1]))
    except (OSError, ValueError) as error:
        sys.exit(f"FAIL: {error}")
