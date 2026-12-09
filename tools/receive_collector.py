#!/usr/bin/env python3
"""Receive a Collector v1 snapshot without running or modifying its contents."""

import argparse
from collections import Counter
from contextlib import closing, contextmanager
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import plistlib
import re
import shutil
import sqlite3
import stat
import sys
import tempfile
from urllib.parse import urlsplit
import zipfile


LABEL = "jp.eigonou.collector-receiver"
LOCAL_ROOT = Path.home() / "Library/Application Support/EigonouCollector"
MIB = 1024 * 1024
ARCHIVE_LIMIT = 256 * MIB
MEMBER_LIMITS = {
    "collector.sqlite3": 512 * MIB,
    "documents.jsonl": 512 * MIB,
    "manifest.json": 64 * 1024,
    "M4での使い方.txt": 64 * 1024,
}
TOTAL_LIMIT = 768 * MIB
LINE_LIMIT = 16 * MIB
DIGEST = re.compile(r"[a-f0-9]{64}")
ARCHIVE = re.compile(r"eigonou-(\d{8}T\d{12}Z)\.zip")
MANIFEST_FIELDS = (
    "format_version", "created_at_utc", "documents", "ready", "held", "database_sha256", "archive",
)
IDENTITY = ("source_id", "page_id", "revision_id", "content_hash")


class InvalidSnapshot(ValueError):
    pass


def require(valid, message):
    if not valid:
        raise InvalidSnapshot(message)


def utc_now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


@contextmanager
def regular_input(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        require(stat.S_ISREG(os.fstat(stream.fileno()).st_mode), f"{path.name}: not a regular file")
        yield stream


def read_json(path, limit=64 * 1024):
    with regular_input(path) as stream:
        data = stream.read(limit + 1)
    require(len(data) <= limit, f"{path.name}: size limit exceeded")
    value = json.loads(data)
    require(isinstance(value, dict), f"{path.name}: expected a JSON object")
    return value


def atomic_write(path, data, mode=0o600):
    with tempfile.TemporaryDirectory(prefix=".write-", dir=path.parent) as staging:
        temporary = Path(staging) / path.name
        with temporary.open("wb") as stream:
            stream.write(data)
            os.fchmod(stream.fileno(), mode)
            stream.flush()
            os.fsync(stream.fileno())
        temporary.replace(path)


def write_json(path, value, mode=0o600):
    atomic_write(path, (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode(), mode)


def valid_digest(value):
    return isinstance(value, str) and DIGEST.fullmatch(value) is not None


def read_latest(drive):
    latest = read_json(drive / "latest.json")
    validate_latest_fields(latest)
    name = latest.get("archive")
    match = ARCHIVE.fullmatch(name) if isinstance(name, str) else None
    require(match and match[1] == latest.get("created_at_utc"), "latest.json: invalid archive name or timestamp")
    datetime.strptime(match[1], "%Y%m%dT%H%M%S%fZ")
    return latest


def copy_and_hash(source, destination, limit):
    digest = hashlib.sha256()
    total = 0
    while True:
        chunk = source.read(MIB)
        if not chunk:
            break
        total += len(chunk)
        require(total <= limit, "snapshot file exceeds size limit")
        digest.update(chunk)
        destination.write(chunk)
    destination.flush()
    os.fsync(destination.fileno())
    return digest.hexdigest(), total


def extract(archive, target):
    with zipfile.ZipFile(archive) as bundle:
        members = bundle.infolist()
        names = {member.orig_filename for member in members}
        require(len(members) == len(MEMBER_LIMITS) and names == MEMBER_LIMITS.keys(),
                "ZIP: unexpected, missing, or duplicate member names")
        require(sum(member.file_size for member in members) <= TOTAL_LIMIT, "ZIP: total size limit exceeded")
        for member in members:
            kind = stat.S_IFMT(member.external_attr >> 16)
            require(kind in (0, stat.S_IFREG) and not member.is_dir() and not (member.external_attr & 0x10),
                    "ZIP: non-regular member")
            require(not (member.flag_bits & 1), "ZIP: encrypted member")
            require(member.file_size <= MEMBER_LIMITS[member.filename], "ZIP: member size limit exceeded")
        for member in members:
            with bundle.open(member) as source, (target / member.filename).open("xb") as destination:
                digest, size = copy_and_hash(source, destination, member.file_size)
            require(size == member.file_size, "ZIP: member size mismatch")
            if member.filename == "collector.sqlite3":
                yield digest


def documents(path):
    with regular_input(path) as stream:
        line_number = 0
        while True:
            line = stream.readline(LINE_LIMIT + 1)
            if not line:
                return
            line_number += 1
            require(len(line) <= LINE_LIMIT, f"JSONL line {line_number}: size limit exceeded")
            row = json.loads(line)
            require(isinstance(row, dict), f"JSONL line {line_number}: expected an object")
            yield line_number, row


def is_text(value):
    return isinstance(value, str) and bool(value.strip())


def is_web_url(value):
    if not is_text(value):
        return False
    url = urlsplit(value)
    return url.scheme in ("https", "http") and bool(url.hostname) and url.username is None


def check_document(row, number):
    def check(valid, field):
        require(valid, f"JSONL line {number}: invalid {field}")

    for field in ("document_id", "page_id"):
        check(type(row.get(field)) is int and row[field] > 0, field)
    for field in ("source_id", "source_name", "title", "original_text", "original_format",
                  "revision_id", "revision_timestamp", "retrieved_at", "attribution",
                  "commercial_use_status", "review_status"):
        check(is_text(row.get(field)), field)
    for field in ("source_url", "permalink", "history_url"):
        check(is_web_url(row.get(field)), field)
    for field in ("categories", "subcategories", "topics"):
        values = row.get(field)
        check(isinstance(values, list) and all(map(is_text, values)), field)
    check("published_at" in row and (row["published_at"] is None or is_text(row["published_at"])), "published_at")
    license_info = row.get("license")
    check(isinstance(license_info, dict) and is_text(license_info.get("text"))
          and is_web_url(license_info.get("url")), "license")
    check(type(row.get("suitability_score")) is int and 0 <= row["suitability_score"] <= 100, "suitability_score")
    check(row.get("processing_status") in ("ready", "held"), "processing_status")
    check(valid_digest(row.get("content_hash"))
          and hashlib.sha256(row["original_text"].encode("utf-8")).hexdigest() == row["content_hash"],
          "content_hash")


def validate_database(target, latest):
    uri = (target / "collector.sqlite3").as_uri() + "?mode=ro&immutable=1"
    with closing(sqlite3.connect(uri, uri=True)) as db:
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA query_only=ON")
        require(db.execute("PRAGMA integrity_check").fetchall() == [("ok",)], "SQLite integrity_check failed")
        table = db.execute("SELECT type FROM sqlite_master WHERE name='documents'").fetchone()
        require(table == ("table",), "SQLite: documents table missing")
        number_of_rows = db.execute("SELECT count(*) FROM documents").fetchone()[0]
        require(number_of_rows == latest["documents"], "SQLite: document count mismatch")

        counts = Counter()
        seen_ids = set()
        seen_keys = set()
        sql = "SELECT source_id, page_id, source_url, content_hash, processing_status, metadata FROM documents WHERE id=?"
        for number, row in documents(target / "documents.jsonl"):
            check_document(row, number)
            identifier = row["document_id"]
            key = tuple(row[field] for field in IDENTITY)
            require(identifier not in seen_ids and key not in seen_keys, f"JSONL line {number}: duplicate identity")
            seen_ids.add(identifier)
            seen_keys.add(key)
            stored = db.execute(sql, (identifier,)).fetchone()
            columns = ("source_id", "page_id", "source_url", "content_hash", "processing_status")
            require(stored and stored[:5] == tuple(row[field] for field in columns),
                    f"JSONL line {number}: SQLite columns differ")
            metadata = {k: v for k, v in row.items() if k != "document_id"}
            require(json.loads(stored[5]) == metadata, f"JSONL line {number}: SQLite metadata differs")
            counts[row["processing_status"]] += 1
        require(len(seen_ids) == number_of_rows and all(counts[k] == latest[k] for k in ("ready", "held")),
                "JSONL: document or status count mismatch")


def current_receipt(root):
    path = root / "current.json"
    return read_json(path) if path.exists() else None


def validate_latest_fields(latest):
    require(type(latest.get("format_version")) is int and latest["format_version"] == 1,
            "latest.json: unsupported format_version")
    for field in ("documents", "ready", "held"):
        require(type(latest.get(field)) is int and latest[field] >= 0, f"latest.json: invalid {field} count")
    require(latest["documents"] == latest["ready"] + latest["held"], "latest.json: inconsistent counts")
    for field in ("archive_sha256", "database_sha256"):
        require(valid_digest(latest.get(field)), f"latest.json: invalid {field}")


def stage_snapshot(source_path, archive, target, latest, manifest_fields=MANIFEST_FIELDS):
    digest = latest["archive_sha256"]
    with regular_input(source_path) as source, archive.open("xb") as destination:
        actual, _ = copy_and_hash(source, destination, ARCHIVE_LIMIT)
    require(actual == digest, "archive SHA-256 mismatch; Drive may still be syncing")
    target.mkdir(mode=0o700)
    require(list(extract(archive, target)) == [latest["database_sha256"]], "database SHA-256 mismatch")
    manifest = read_json(target / "manifest.json")
    require(all(type(manifest.get(key)) is type(latest[key]) and manifest[key] == latest[key]
                for key in manifest_fields), "ZIP manifest does not match latest.json")
    validate_database(target, latest)
    receipt = {key: latest[key] for key in (*manifest_fields, "archive_sha256")}
    receipt.update(received_at_utc=utc_now(), validation="passed")
    write_json(target / "receipt.json", receipt, mode=0o400)
    for name in MEMBER_LIMITS:
        (target / name).chmod(0o400)
    return receipt


def receive(drive, root, current):
    latest = read_latest(drive)
    digest = latest["archive_sha256"]
    if current and digest == current["archive_sha256"]:
        return "unchanged", current
    if current and latest["created_at_utc"] < current["created_at_utc"]:
        return "older_snapshot_ignored", current
    require(not current or latest["created_at_utc"] != current["created_at_utc"],
            "latest.json: same timestamp as current snapshot with a different hash")

    snapshots = root / "snapshots"
    snapshots.mkdir(exist_ok=True, mode=0o700)
    accepted = snapshots / digest
    if accepted.exists():
        receipt = read_json(accepted / "receipt.json")
        require(all(receipt.get(key) == latest[key] for key in (*MANIFEST_FIELDS, "archive_sha256")),
                "local receipt does not match latest.json")
    else:
        with tempfile.TemporaryDirectory(prefix=".incoming-", dir=root) as temp:
            temp = Path(temp)
            target = temp / "snapshot"
            receipt = stage_snapshot(drive / latest["archive"], temp / "download.zip", target, latest)
            target.rename(accepted)
    write_json(root / "current.json", receipt)
    return "received", receipt


def receive_with_status(drive, root):
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (root / "receiver.lock").open("a+b") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)
        logger = logging.getLogger(LABEL)
        handler = RotatingFileHandler(root / "receiver.log", maxBytes=MIB, backupCount=3, encoding="utf-8")
        logger.addHandler(handler)
        logger.setLevel(logging.INFO)
        checked_at = utc_now()
        current = None
        try:
            current = current_receipt(root)
            state, current = receive(drive, root, current)
            report = {"outcome": state, "checked_at_utc": checked_at, "current": current}
        except (OSError, ValueError, RuntimeError, sqlite3.Error, zipfile.BadZipFile, NotImplementedError) as error:
            report = {"outcome": "retry", "checked_at_utc": checked_at, "current": current,
                      "error": f"{type(error).__name__}: {error}"}
        logger.info("%s", json.dumps(report, ensure_ascii=False))
        write_json(root / "status.json", report)
        print(json.dumps(report, ensure_ascii=False))
        logger.removeHandler(handler)
        handler.close()
        return 1 if report["outcome"] == "retry" else 0


def enqueue(root):
    receipt = current_receipt(root)
    require(receipt is not None and valid_digest(receipt.get("archive_sha256")), "no valid received snapshot")
    digest = receipt["archive_sha256"]
    source = root / "snapshots" / digest / "documents.jsonl"
    with closing(sqlite3.connect(root / "processing.sqlite3")) as db, db:
        db.execute("""
            CREATE TABLE IF NOT EXISTS candidates (
                source_id TEXT NOT NULL, page_id INTEGER NOT NULL, revision_id TEXT NOT NULL,
                content_hash TEXT NOT NULL, archive_sha256 TEXT NOT NULL,
                collector_document_id INTEGER NOT NULL, queued_at_utc TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'pending',
                PRIMARY KEY (source_id, page_id, revision_id, content_hash)
            )
        """)
        changes_before = db.total_changes
        db.executemany("""
            INSERT INTO candidates (source_id, page_id, revision_id, content_hash, archive_sha256,
                                    collector_document_id, queued_at_utc)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (source_id, page_id, revision_id, content_hash) DO NOTHING
        """, (
            (*[row[field] for field in IDENTITY], digest, row["document_id"], receipt["received_at_utc"])
            for _, row in documents(source) if row["processing_status"] == "ready"
        ))
        print(json.dumps({"added_candidates": db.total_changes - changes_before, "archive_sha256": digest}))


def discover_drive():
    drives = sorted((Path.home() / "Library/CloudStorage").glob("GoogleDrive-*/*/EigonouCollector"))
    matches = [path for path in drives if path.is_dir()]
    require(len(matches) == 1, "Google Drive collector folder not uniquely found; pass --drive")
    return matches[0]


def install(drive, root, hour):
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    installed = root / "receiver.py"
    atomic_write(installed, Path(__file__).read_bytes(), mode=0o500)
    agents = Path.home() / "Library/LaunchAgents"
    agents.mkdir(exist_ok=True, mode=0o700)
    config = {
        "Label": LABEL,
        "ProgramArguments": [sys.executable, "-B", str(installed), "receive", "--drive", str(drive),
                             "--root", str(root)],
        "StartCalendarInterval": {"Hour": hour, "Minute": 0},
        "StandardOutPath": "/dev/null",
        "StandardErrorPath": str(root / "launchd-error.log"),
    }
    plist = agents / f"{LABEL}.plist"
    atomic_write(plist, plistlib.dumps(config))
    print(plist)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("receive", "enqueue", "install"))
    parser.add_argument("--drive", type=Path)
    parser.add_argument("--root", type=Path, default=LOCAL_ROOT)
    parser.add_argument("--hour", type=int, default=9, choices=range(24), metavar="0-23")
    args = parser.parse_args()
    root = args.root.expanduser().resolve()
    if args.command == "enqueue":
        enqueue(root)
    else:
        drive = args.drive.expanduser().resolve() if args.drive else discover_drive()
        if args.command == "install":
            install(drive, root, args.hour)
        else:
            return receive_with_status(drive, root)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, sqlite3.Error) as error:
        sys.exit(f"{type(error).__name__}: {error}")
