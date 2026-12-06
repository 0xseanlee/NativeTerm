#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
import hashlib
from pathlib import Path
import sys

first = """#!/bin/sh
set -eu
printf 'NT_INITIAL_BYTES %s\\n' "$(wc -c < "$0" | tr -d ' ')"
printf 'NT_INITIAL_SHA %s\\n' "$(sha256sum "$0" | cut -d ' ' -f 1)"
cat >/dev/null <<'PAYLOAD'
""".encode()
end = """PAYLOAD
printf 'NT_INITIAL_STDOUT 繁體中文\\n'
printf 'NT_INITIAL_STDERR 繁體中文\\n' >&2
""".encode()
row = ("繁體中文 " * 30 + "\n").encode()
count, leftover = divmod(1024 * 1024 - len(first) - len(end) - 1, len(row))
data = first + row * count + b"x" * leftover + b"\n" + end
assert len(data) == 1024 * 1024
Path(sys.argv[1]).write_bytes(data)
print(hashlib.sha256(data).hexdigest())
