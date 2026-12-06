#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Seed two isolated simulator copies of a synthetic Phase 3 legacy Alpine fixture."""

import argparse
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import uuid


def guest_paths(db_path, names):
    with closing(sqlite3.connect(f"{db_path.as_uri()}?mode=ro", uri=True)) as db:
        return {name: db.execute("select inode from paths where path=?", (name.encode(),)).fetchone()
                for name in names}


def snapshot(root):
    if not root.is_dir():
        raise FileNotFoundError(root)
    files = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"unexpected symlink in synthetic test source: {path}")
        if path.is_file():
            with path.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
            stat = path.stat()
            files[path.relative_to(root).as_posix()] = [stat.st_ino, stat.st_nlink, digest]
    return files


def copy_fixture(source, destination):
    links = {}

    def copy_file(src, dst):
        info = os.stat(src)
        key = (info.st_dev, info.st_ino)
        if key in links:
            os.link(links[key], dst)
        else:
            shutil.copy2(src, dst)
            links[key] = dst

    shutil.copytree(source, destination, symlinks=True, copy_function=copy_file,
                    ignore=shutil.ignore_patterns("meta.db-shm"))


def seed(evidence, container, source):
    source = source.resolve(strict=True)
    doc = source / "data/root/Documents/phase3.txt"
    if source.name != "Alpine" or doc.read_bytes() != b"phase3 document\n":
        raise ValueError("use the synthetic legacy root from the previous Phase 3 persistence test")
    parent = container / "Library/Application Support/NativeTerm/UITests"
    roots = [parent / str(uuid.uuid4()).upper() for _ in range(2)]
    names = ["/root/Documents/" + name for name in ("phase3.txt", "hardlink", "CaseProbe", "caseprobe")]
    before = {}
    for index, root in enumerate(roots):
        legacy = root / "Alpine"
        copy_fixture(source, legacy)
        if index == 0:
            identities = guest_paths(legacy / "meta.db", names)
            assert identities[names[0]] == identities[names[1]] and identities[names[2]] and identities[names[3]] is None
        else:
            # Simulate the historical store mismatch with an extra metadata alias:
            # both BLOBs resolve to the same host path on case-insensitive APFS.
            with closing(sqlite3.connect(legacy / "meta.db")) as db, db:
                updated = db.execute("insert into paths select ?,inode from paths where path=?",
                                     (names[3].encode(), names[2].encode()))
                assert updated.rowcount == 1
        before[root.name] = snapshot(legacy)
        print(f"Isolated legacy {'success' if index == 0 else 'failure'} fixture: {root.name} ({len(before[root.name])} files)")
    (evidence / "roots.txt").write_text(" ".join(root.name for root in roots) + "\n")
    (evidence / "legacy-before.json").write_text(json.dumps(before, indent=2) + "\n")
    (evidence / "legacy-inodes.json").write_text(json.dumps(identities, indent=2) + "\n")


def verify(evidence, container):
    sources = json.loads((evidence / "legacy-before.json").read_text())
    parent = container / "Library/Application Support/NativeTerm/UITests"
    positive, negative = (parent / root_id for root_id in sources)
    (evidence / "legacy-after.json").write_text(json.dumps(
        {root.name: snapshot(root / "Alpine") for root in (positive, negative)}, indent=2) + "\n")
    assert json.loads((evidence / "legacy-after.json").read_text()) == sources, "legacy bytes or host inode changed"
    for root in (positive, negative):
        assert not list(root.glob(".import-*")), "migration left unpublished staging data"
    assert not (negative / "Alpine-case-v1").exists(), "failed migration published a new root"
    saved = json.loads((evidence / "legacy-inodes.json").read_text())
    names = list(saved)
    updated = guest_paths(positive / "Alpine-case-v1/meta.db", names)
    assert [list(updated[name]) for name in names[:3]] == [saved[name] for name in names[:3]]
    assert updated[names[3]] != updated[names[2]] and updated[names[3]] is not None
    logs = b"\n".join(path.read_bytes().replace(b"\r\n", b"\n") for path in (evidence / "guest").rglob("*.pty"))
    for marker in (b"NT_P3_MIGRATED", b"NT_P3_MIGRATION_RESTORED"):
        assert b"\n" + marker + b"\n" in logs, marker
    print("PASS: migrated the previous synthetic root, preserving guest inodes, data, links and installed tools")
    print("PASS: both legacy source copies unchanged, failed migration published no replacement")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("seed", "verify"))
    parser.add_argument("evidence", type=Path)
    parser.add_argument("container", type=Path)
    parser.add_argument("source", type=Path, nargs="?")
    args = parser.parse_args()
    if args.mode == "seed":
        seed(args.evidence, args.container, args.source)
    else:
        verify(args.evidence, args.container)
