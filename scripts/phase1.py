#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Run the local core regression in distinct iOS Simulator app processes."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo


ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / ".build/poc/Build/Products/Release-iphonesimulator/NativeTerm.app"
BUNDLE = "org.nativeterm.poc"


def command(*arguments, timeout=25, env=None):
    return subprocess.run(arguments, check=True, capture_output=True, text=True,
                          timeout=timeout, env=env).stdout.strip()


def simctl(*arguments, env=None):
    return command("xcrun", "simctl", *arguments, env=env)


def read_pty(directory, name):
    return (directory / name).read_bytes().replace(b"\r\n", b"\n")


def check_smoke(directory, result):
    assert (result["boot"], result["shellExit"], result["ptyExit"]) == (0, 37, 23), result
    assert (directory / "stdout.log").read_bytes() == (
        "繁體中文 stdin\naarch64\nPIPELINE\nredirected\nSIGUSR1 handled\n".encode()
    )
    assert (directory / "stderr.log").read_bytes() == b"stderr marker\n"
    tty = read_pty(directory, "pty.log")
    assert b"24 40\n" in tty and "PTY received: 終端輸入\n".encode() in tty, tty


def check_interrupted_pipe(directory, result):
    assert result["stability"]["interruptedPipeExit"] == 137, result
    pipe = directory / "interrupted-pipe"
    assert (pipe / "stdout.log").read_bytes() == "before interrupt: 繁體中文 stdin\n".encode()
    assert (pipe / "stderr.log").read_bytes() == b"before interrupt: stderr\n"


def check_job_control(directory, result):
    tty = read_pty(directory, "interactive-pty.log")

    def process_record(label):
        match = re.search(rb"^NT_" + label + rb" (\d+) (\d+) (\d+) (\d+) (\d+)$", tty, re.MULTILINE)
        assert match, f"missing guest /proc record NT_{label.decode()}"
        return tuple(map(int, match.groups()))

    shell, shell_pgid, sid, device, shell_fg = process_record(b"SHELL")
    bg, bg_pgid, bg_sid, _, _ = process_record(b"BG")
    job, job_pgid, job_sid, job_device, job_fg = process_record(b"JOB")
    assert shell == result["stability"]["interactivePID"] == shell_pgid == sid == shell_fg
    assert bg == bg_pgid and job == job_pgid == job_fg
    assert len({shell_pgid, bg_pgid, job_pgid}) == 3
    assert sid == bg_sid == job_sid and device == job_device and device != 0
    background = re.search(rb"^NT_BG_ALIVE (\d+) ([^\n])$", tty, re.MULTILINE)
    assert background and int(background[1]) == bg and background[2] not in (b"Z", b"X")
    assert process_record(b"SHELL_POST") == (shell, shell_pgid, sid, device, shell_pgid)
    markers = [
        b"NT_INITIAL 24 40\n",
        "NT_JOB_INPUT 繁體中文 foreground\n".encode(),
        b"NT_WINCH 31 73\n", b"NT_WINCH 42 100\n",
        b"NT_SIGINT\n", b"NT_JOB_EXIT 130\n", background.group() + b"\n",
    ]
    position = 0
    for marker in markers:
        index = tty.find(marker, position)
        assert index >= 0, f"missing or out-of-order PTY marker: {marker!r}"
        position = index + len(marker)


def check_reopened(directory, result):
    details = result["stability"]
    assert details["interactiveExit"] == 137 and details["interactiveWaitStatus"] == 9, details
    original = read_pty(directory, "interactive-pty.log")
    assert b"NT_BEFORE_KILL stdout\n" in original and b"NT_BEFORE_KILL stderr\n" in original
    assert details["reopenedExit"] == 23, details
    assert details["reopenedPID"] > 0 and details["reopenedPID"] != details["interactivePID"]
    reopened = read_pty(directory, "reopened-pty.log")
    assert b"24 40\n" in reopened and "PTY received: 終端輸入\n".encode() in reopened
    assert b"NT_BEFORE_KILL" not in reopened


def check_serial_sessions(directory, result):
    assert result["mode"] == "sessions" and result["serial"] == ["PASS"] * 12, result


def check_parallel_sessions(directory, result):
    assert result["mode"] == "sessions" and result["parallel"] == ["PASS"] * 8, result
    assert len(list(directory.rglob("*.pty"))) == 28


def run(device, container, target, previous_pids, sessions):
    probe_id = str(uuid.uuid4()).upper()
    source = container / "Documents/Probes" / probe_id
    stderr_path = target / "app.stderr"
    env = {**os.environ, "SIMCTL_CHILD_NATIVETERM_PROBE_ID": probe_id}
    mode = "--session-regression" if sessions else "--stability"
    launched = simctl("launch", "--terminate-running-process", f"--stdout={target / 'app.stdout'}",
                      f"--stderr={stderr_path}", device, BUNDLE, mode, env=env)
    print(f"Cold app process {launched}, probe {probe_id}")
    host_pid = int(launched.rsplit(":", 1)[1].strip())
    assert host_pid not in previous_pids, f"host process reused: {host_pid}"
    previous_pids.add(host_pid)

    def forward_stderr(offset):
        if stderr_path.is_file():
            with stderr_path.open("rb") as log:
                log.seek(offset)
                sys.stdout.buffer.write(log.read())
                sys.stdout.flush()
                return log.tell()
        return offset

    deadline = time.monotonic() + (240 if sessions else 45)
    offset = 0
    try:
        while not (source / "result.json").exists():
            offset = forward_stderr(offset)
            if time.monotonic() >= deadline:
                raise TimeoutError("app did not publish result.json")
            try:
                os.kill(host_pid, 0)
            except ProcessLookupError as error:
                raise RuntimeError("app exited before publishing result.json") from error
            time.sleep(0.05)
        # The guest shell exited. Verify the same app process stayed alive.
        assert Path(command("ps", "-p", str(host_pid), "-o", "comm=")).name == "NativeTerm"
    finally:
        forward_stderr(offset)
        if source.is_dir():
            shutil.copytree(source, target / "guest")
    result = json.loads((target / "guest/result.json").read_text())
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=5, help="number of separate app launches")
    parser.add_argument("--evidence", type=Path, required=True)
    parser.add_argument("--sessions", action="store_true", help="exercise sequential and parallel guest sessions")
    args = parser.parse_args()
    if not __debug__:
        parser.error("run without Python optimization to keep the assertions enabled")
    if args.runs < 1:
        parser.error("--runs must be positive")
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    booted = json.loads(simctl("list", "devices", "booted", "-j"))["devices"]
    requested = os.environ.get("SIMULATOR_ID", "booted").lower()
    candidates = [(runtime, entry) for runtime, entries in booted.items() for entry in entries
                  if runtime.startswith("com.apple.CoreSimulator.SimRuntime.iOS-")
                  and requested in {"booted", entry["udid"].lower()}]
    if len(candidates) != 1:
        parser.error("boot one iOS Simulator or set SIMULATOR_ID to its booted UDID")
    runtime, entry = candidates[0]
    device = entry["udid"]
    metadata = {
        "started": datetime.now(ZoneInfo("Asia/Taipei")).isoformat(timespec="seconds"),
        "xcode": command("xcodebuild", "-version"),
        "sdk": command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"),
        "runtime": runtime, "simulator": entry["name"], "simulatorID": device,
        "coreCommit": command("git", "-C", str(ROOT / ".build/dependencies/ios-linuxkit"), "rev-parse", "HEAD"),
        "appSHA256": hashlib.sha256((APP / "NativeTerm").read_bytes()).hexdigest(),
        "sourcesSHA256": {str(path): hashlib.sha256((ROOT / path).read_bytes()).hexdigest() for path in
                          map(Path, ["App/ProbeEngine.m", "App/ProbeEngine.h", "App/GuestTerminal.h",
                                     "App/GuestTools/top",
                                     "App/main.m", "App/Info.plist",
                                     "scripts/phase1.py", "scripts/prepare-core.sh",
                                     "patches/ios-linuxkit-fakefs-case.patch",
                                     "patches/ios-linuxkit-proc-poll.patch",
                                     "patches/ios-linuxkit-proc-smaps.patch",
                                     "patches/ios-linuxkit-session-reap.patch"])},
    }
    (evidence / "environment.json").write_text(json.dumps(metadata, indent=2) + "\n")
    print(json.dumps(metadata, indent=2))
    simctl("install", device, str(APP))
    container = Path(simctl("get_app_container", device, BUNDLE, "data"))
    runs = []
    previous_pids = set()
    for index in range(1, args.runs + 1):
        target = evidence / f"run-{index:02d}"
        target.mkdir()
        checks = [
            ("ARM64 shell, UTF-8 and independent stream bytes", check_smoke),
            ("Independent stdout/stderr logs after forced guest termination", check_interrupted_pipe),
            ("Foreground job group, live SIGWINCH, Ctrl+C and background isolation", check_job_control),
            ("Abnormal guest exit and fresh PTY session in the same app", check_reopened),
        ]
        if args.sessions:
            checks = [
                ("Sequential shell creation and normal exit (12)", check_serial_sessions),
                ("Parallel sessions with foreground/background cleanup (8)", check_parallel_sessions),
            ]
        statuses = {}
        try:
            result = run(device, container, target, previous_pids, args.sessions)
            statuses["Cold app launch and liveness"] = "PASS"
            for label, check in checks:
                try:
                    check(target / "guest", result)
                    statuses[label] = "PASS"
                except (AssertionError, KeyError, OSError) as error:
                    statuses[label] = f"FAIL {error}".strip()
        except (AssertionError, OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
            statuses["Cold app launch and liveness"] = f"FAIL {error}".strip()
            statuses.update({label: "NOT TESTED" for label, _ in checks})
            with (target / "native.log").open("w") as log:
                subprocess.run(["xcrun", "simctl", "spawn", device, "log", "show", "--last", "2m",
                                "--predicate", 'process == "NativeTerm"', "--style", "compact"],
                               stdout=log, stderr=subprocess.STDOUT, timeout=20, check=False)
        for label, status in statuses.items():
            print(f"{status} — {label}")
        runs.append(statuses)
    (evidence / "summary.json").write_text(json.dumps(runs, indent=2) + "\n")
    print(f"Evidence: {evidence}")
    return 0 if all(status == "PASS" for case in runs for status in case.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
