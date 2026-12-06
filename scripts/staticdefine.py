#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Generate the pinned LinuxKit assembler offsets without shell word splitting."""
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys

commands, source, output, depfile, header = sys.argv[1:]
entries = json.loads(Path(commands).read_text())
entry = next(item for item in entries if item["file"].endswith("asbestos/asbestos.c"))
arguments = shlex.split(entry["command"])
arguments = arguments[:arguments.index("-MD")]
assembly = subprocess.check_output(
    arguments + ["-MD", "-MQ", output, "-MF", depfile, "-include", header,
                 "-S", "-o", "-", source],
    text=True,
)
lines = []
for line in assembly.splitlines():
    match = re.fullmatch(r'\s*\.ascii\s+"->(.*)"\s*', line)
    if not match:
        continue
    record = match[1]
    if record.startswith("#"):
        lines.append(f"/* {record[1:]} */")
    elif record:
        name, value, field = record.split(maxsplit=2)
        lines.append(f"#define {name} {value.lstrip('#$')} /* {field} */")

if not any(line.startswith("#define CPU_pc ") for line in lines):
    sys.exit("LinuxKit assembler did not emit CPU_pc")
Path(output).write_text("\n".join(lines) + "\n")
