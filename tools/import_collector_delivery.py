#!/usr/bin/env python3
"""Receive a paired M1 article and raw delivery into the local Collector inbox."""

import argparse
from datetime import datetime
import fcntl
from pathlib import Path
import re
import sqlite3
import sys
import tempfile
import zipfile
import zlib

from check_collector_handoff import ARTICLES, VOCABULARY, check_handoff
from receive_collector import (
    LOCAL_ROOT, discover_drive, read_json, require, stage_snapshot,
    validate_latest_fields, valid_digest, write_json,
)


def read_pair(article_folder, raw_folder):
    article = read_json(article_folder / "latest.json")
    raw = read_json(raw_folder / "latest.json")
    require(article.get("kind") == ARTICLES and valid_digest(article.get("archive_sha256")),
            "加工済みZIPの案内を確認できません。")
    validate_latest_fields(raw)
    name = raw.get("archive")
    require(isinstance(name, str) and re.fullmatch(r"eigonou-raw-[0-9a-f]{24}\.zip", name),
            "原文ZIPのファイル名が想定と異なります。")
    require(isinstance(raw.get("created_at_utc"), str)
            and datetime.fromisoformat(raw["created_at_utc"]).utcoffset() is not None,
            "原文ZIPの日時が不正です。")
    require(article.get("raw_archive") == name and article.get("raw_archive_sha256") == raw["archive_sha256"]
            and raw.get("article_archive") == article.get("archive"),
            "加工済みZIPと原文ZIPの組み合わせが揃っていません。Google Driveの同期後に再実行してください。")
    require(article.get("articles") == raw["documents"] == raw["ready"] > 0,
            "加工済みZIPと原文ZIPの記事数が一致しません。")
    return article, raw


def import_delivery(drive, inbox):
    article_folder = drive / "processed/articles"
    raw_folder = drive / "raw-for-articles"
    inbox.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (inbox / ".receiver.lock").open("a+b") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        article, raw = read_pair(article_folder, raw_folder)
        target = inbox / article["archive_sha256"]
        if target.exists():
            receipt = read_json(target / "delivery-receipt.json")
            require(receipt["archive_sha256"] == article["archive_sha256"]
                    and receipt["raw_archive_sha256"] == raw["archive_sha256"],
                    "保存済みの受信記録が今回の案内と一致しません。")
            return "unchanged", target, receipt

        with tempfile.TemporaryDirectory(prefix=".incoming-", dir=inbox) as directory:
            staging = Path(directory)
            raw_root = staging / "raw"
            snapshots = raw_root / "snapshots"
            snapshots.mkdir(parents=True, mode=0o700)
            raw_receipt = stage_snapshot(raw_folder / raw["archive"], staging / "raw.zip",
                                         snapshots / raw["archive_sha256"], raw,
                                         manifest_fields=tuple(key for key in raw if key != "archive_sha256"))
            write_json(raw_root / "current.json", raw_receipt, mode=0o400)
            report = check_handoff(article_folder, raw_root, VOCABULARY, articles_inbox=staging / "articles")
            require(report["archive_sha256"] == article["archive_sha256"],
                    "受信中にDriveの最新版が更新されました。もう一度実行してください。")
            require(len(report["articles"]) == raw["documents"]
                    and all(item["source_verified"] for item in report["articles"]),
                    "一部の記事を固定版原文と照合できませんでした。")

            staged_pair = Path(report["saved_to"])
            raw_root.rename(staged_pair / "raw")
            receipt = {
                "archive_sha256": article["archive_sha256"],
                "raw_archive_sha256": raw["archive_sha256"],
                "articles": len(report["articles"]),
                "lessons": report["lessons"],
                "units": report["units"],
                "received_at_utc": raw_receipt["received_at_utc"],
            }
            write_json(staged_pair / "delivery-receipt.json", receipt, mode=0o400)
            staged_pair.rename(target)
    return "received", target, receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drive", type=Path)
    parser.add_argument("--inbox", type=Path, default=LOCAL_ROOT / "article-deliveries")
    args = parser.parse_args()
    try:
        state, path, receipt = import_delivery(args.drive or discover_drive(), args.inbox.expanduser().resolve())
    except (OSError, ValueError, RuntimeError, TypeError, AttributeError, KeyError,
            EOFError, sqlite3.Error, zipfile.BadZipFile, zlib.error) as error:
        print(f"取り込み保留。Google Driveの同期を確認してください。\n詳細: {error}", file=sys.stderr)
        return 1
    print("取り込み済みの便です。" if state == "unchanged" else "取り込み完了。全記事を固定版原文と照合しました。")
    print(f"{receipt['articles']}記事・{receipt['lessons']}レッスン・{receipt['units']}本文単位")
    print(f"保存先: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
