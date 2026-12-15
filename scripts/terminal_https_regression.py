#!/usr/bin/env python3
"""NativeTerm/iSH diagnostics. No credentials, no package installation.
Run in foreground. Tests use a dummy stdin marker and public npm endpoints.
"""
import os, pty, select, shutil, subprocess, sys, termios, time

failed = []
skipped = []

def case(name, fn):
    try:
        fn()
        print("PASS", name, flush=True)
    except Exception as exc:
        print("FAIL", name, type(exc).__name__, str(exc)[:100], flush=True)
        failed.append(name)

def command(name, args, timeout=15):
    def run():
        p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=timeout)
        # Never print arbitrary environment/configuration or HTTP headers.
        if p.returncode:
            raise RuntimeError("exit " + str(p.returncode))
    if not shutil.which(args[0]):
        skipped.append(name)
        print("SKIP", name, flush=True)
    else:
        case(name, run)

def tty_test():
    master, slave = pty.openpty()
    proc = None
    try:
        original = termios.tcgetattr(slave)
        proc = subprocess.Popen(["/bin/sh", "-c",
            'stty -echo || exit 11; printf "READY\\n"; '
            'IFS= read -r value || exit 12; stty echo || exit 13; '
            '[ "$value" = NT_DUMMY_INPUT ] || exit 14; printf "DONE\\n"'],
            stdin=slave, stdout=slave, stderr=slave)
        def until(marker):
            data = b""
            deadline = time.monotonic() + 5
            while marker not in data:
                remaining = deadline - time.monotonic()
                if remaining <= 0 or not select.select([master], [], [], remaining)[0]:
                    raise RuntimeError("PTY timeout")
                data += os.read(master, 4096)
            return data
        until(b"READY")
        assert not termios.tcgetattr(slave)[3] & termios.ECHO, "echo still on"
        os.write(master, b"NT_DUMMY_INPUT\n")
        data = until(b"DONE")
        assert b"NT_DUMMY_INPUT" not in data, "echo leak"
        assert proc.wait(timeout=5) == 0, "shell failed"
        assert termios.tcgetattr(slave)[3] & termios.ECHO, "echo not restored"
        termios.tcsetattr(slave, termios.TCSANOW, original)
    finally:
        if proc and proc.poll() is None:
            proc.kill()
            proc.wait()
        os.close(master)
        os.close(slave)

case("PTY read / stty -echo / restore", tty_test)
url = "https://registry.npmjs.org/-/ping"
command("curl HTTPS", ["curl", "-fsS", "--max-time", "10", url])
js = """const https=require('node:https');
const req=https.get(process.argv[1], {family:Number(process.argv[2])}, res=>{
res.resume();res.on('end',()=>process.exit(res.statusCode===200?0:3))
});req.setTimeout(10000,()=>req.destroy(new Error('timeout')));
req.on('error',e=>{console.error(e.code||e.name);process.exit(2)});"""
for family in ["0", "4", "6"]:
    # IPv6 may legitimately be unavailable; report separately.
    command("node https family="+family, ["node", "-e", js, url, family])
command("node fetch", ["node", "-e",
    "fetch(process.argv[1],{signal:AbortSignal.timeout(10000)}).then(r=>{if(!r.ok)process.exitCode=3}).catch(()=>process.exitCode=2)", url])
command("npm ping", ["npm","ping","--registry=https://registry.npmjs.org",
                      "--fetch-retries=0","--fetch-timeout=10000"])
command("pnpm view", ["pnpm","view","pnpm","version",
                      "--registry=https://registry.npmjs.org",
                      "--fetch-retries=0","--fetch-timeout=10000"])
print("FAILED:", ",".join(failed) or "none")
print("SKIPPED:", ",".join(skipped) or "none")
sys.exit(bool(failed))
