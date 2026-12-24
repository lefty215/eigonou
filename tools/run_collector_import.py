#!/usr/bin/env python3
"""Run the M4 reading-lesson import, saving checkpoints for each M1 delivery."""

import argparse
from collections import Counter
import fcntl
from importlib.util import find_spec
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile
import zlib

from import_collector_delivery import import_delivery
from plan_collector_lessons import REFERENCE_HEADINGS
from receive_collector import LOCAL_ROOT, MIB, discover_drive, documents, read_json, require, write_json
from register_collector_readings import ROOT, app_source, read_list

REFERENCE_SECTIONS = REFERENCE_HEADINGS | {"literature", "references", "bibliography", "further reading", "external links"}
# 教材に含めない記事。IDは版が変わっても同じページを指す（en: JK business）。
EXCLUDED_SOURCES = ("collector-enwiki-44561110-",)
# 文が欠けていて教材にならないため外したレッスン。次の便で戻さない。
EXCLUDED_LESSONS = {
    "collector-enwikivoyage-127046-5437964-53e4a2e39cc0bc38-reading-031",
    "collector-enwikivoyage-12422-5402612-0007890ae2f1c59e-reading-005",
    "collector-enwikivoyage-9789-5450864-f7b08fb88d4afdc0-reading-052",
    "collector-enwikivoyage-6424-5254284-66c055c66d0d70fb-reading-012",
    "collector-enwikivoyage-6424-5254284-66c055c66d0d70fb-reading-016",
    "collector-enwikivoyage-25317-5385725-0054f21ed9ddca73-reading-013",
    "collector-enwikivoyage-121218-5392971-3ae2972d02cd1537-reading-014",
    "collector-enwikivoyage-37819-5235422-8c80d8e70b10e345-reading-005",
    "collector-enwiki-1299250-1338109925-99a1f19f9afeb01a-reading-127",
    "collector-enwiki-1299250-1338109925-99a1f19f9afeb01a-reading-131",
    "collector-enwikivoyage-36095-5445086-84c8a6ee628c8ace-reading-013",
    "collector-enwikivoyage-19010-5301895-a624201087ad2e24-reading-003",
    "collector-enwikivoyage-186215-5398553-1782cfb773b8b0d5-reading-014",
    "collector-enwiki-3920550-1385829666-862fe4a048561215-reading-014",
    "collector-enwiki-3920550-1385829666-862fe4a048561215-reading-016",
    "collector-enwiki-38059657-1381027585-7d218f06b62ce2cd-reading-027",
    "collector-simplewiki-710547-11018592-e11bbf74452e369c-reading-005",
    "collector-simplewiki-710547-11018592-e11bbf74452e369c-reading-010",
}
COVERS = {
    "science": "computer-science-intro", "technology": "computer-science-intro",
    "food": "japan-travel", "travel": "japan-travel", "culture": "japan-travel",
    "history": "japan-travel", "agriculture": "japan-travel",
    "entertainment": "sf-movies", "business": "technology-business",
}


def run_tool(name, *args, log=None, check=True):
    command = [sys.executable, "-B", str(ROOT / "tools" / name), *map(str, args)]
    if log is None:
        return subprocess.run(command, check=check)
    with log.open("w") as stream:
        return subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, check=check)


def source_screen(candidate):
    if candidate["review_reasons"]:
        return candidate["review_reasons"]
    if candidate["section"].strip().casefold() in REFERENCE_SECTIONS:
        return ["参考文献・関連項目"]
    first = candidate["sentences"][0]["english"].lstrip('“"\'(')
    if first[:1].islower():
        return ["冒頭が文の途中"]
    if any(re.search(r"\b(?:the|this|following) (?:diagram|chart|arrow)\b", unit["english"], re.I)
           for unit in candidate["sentences"]):
        return ["同梱していない図を参照"]
    return []


def choose_lessons(plan_path, output):
    plan = read_json(plan_path, 128 * MIB)
    content = read_json(output / "collector-lessons.json", 128 * MIB)
    registered = {row["id"] for row in content["sentences"]}
    selected, held = [], {}
    for article in plan["articles"]:
        try:
            source = app_source(article["source"])
        except (ValueError, KeyError, TypeError) as error:
            source = None
            source_error = str(error)
        for candidate in article["candidates"]:
            units = candidate["sentences"]
            key = f"{article['document_id']}:{units[0]['id']}"
            reasons = source_screen(candidate) if source else [source_error]
            if source and source["id"].startswith(EXCLUDED_SOURCES):
                reasons.append("教材に含めない題材")
            if source and f"{source['id']}-reading-{units[0]['id']:03}" in EXCLUDED_LESSONS:
                reasons.append("文が欠けているため除外済み")
            if source and any(f"{source['id']}-s{unit['id']:03}" in registered for unit in units):
                reasons.append("既存教材と文が重複")
            if reasons:
                held[key] = reasons
            else:
                selected.append(key)
    return {"lessons": selected, "held": held}


def review_translation(row):
    for unit in row["units"]:
        english, japanese = unit["english"], unit["translation"]
        years = set(re.findall(r"\b(?:1[0-9]{3}|20[0-9]{2})\b", english))
        if years - set(re.findall(r"(?:1[0-9]{3}|20[0-9]{2})", japanese.replace(",", ""))):
            return "英文の年・数値を和訳で確認できない"
        if re.search(r"\bfolklore\b", english, re.I) and "民俗学" in japanese:
            return "伝承を示す folklore が民俗学になっている"
        if re.search(r"^(.{2,12})[はが]、?\1(?:全体|の中)", japanese):
            return "和訳で部分と全体が同じ語になっている"
    return None


def make_catalog(translations, holds, raw_root, output):
    # Use the first supported M1 genre from the verified original snapshot.
    sha = read_json(raw_root / "current.json")["archive_sha256"]
    raw = {row["document_id"]: row for _, row in documents(raw_root / "snapshots" / sha / "documents.jsonl")}
    genres = {row["id"]: row["japaneseLabel"] for row in read_list(ROOT / "content/masters/categories.json")
              if row["axis"] == "genre"}
    existing = read_list(output / "lesson-series.json")
    series, lessons = {}, {}
    occupancy = {row["id"]: len(row["lessonIDs"]) for row in existing}
    series_by_id = {row["id"]: row for row in existing}
    source_titles = {}
    for key, row in translations.items():
        if row["section"].casefold() == row["source"]["title"].casefold():
            source_titles[key.split(":")[0]] = row["translated_section"].strip(" 。.")
    used_titles = Counter()
    for key in sorted(translations, key=lambda value: tuple(map(int, value.split(":")))):
        row = translations[key]
        document_id = key.split(":")[0]
        tags = [tag.casefold() for tag in raw[int(document_id)]["categories"]]
        genre = next((tag for tag in tags if tag in genres), "daily")
        prefix = f"collector-library-{genre}-"
        matching = sorted(name for name in occupancy if name.startswith(prefix))
        series_id = next((name for name in matching if occupancy[name] < 30), None)
        if series_id is None:
            number = max((int(name.rsplit("-", 1)[1]) for name in matching), default=0) + 1
            series_id = f"{prefix}{number:02}"
            # 取り込み直後の仮の入れ物。テーマ別のシリーズ（book-*）へ移すときに題名を付ける。
            title = f"{genres[genre]}の新着記事"
            series_by_id[series_id] = {
                "genreID": genre, "title": title if number == 1 else f"{title} {number}",
                "summary": f"{genres[genre]}の新しく届いた記事。",
                "cover": COVERS.get(genre, "higher-education-intro"),
            }
            occupancy[series_id] = 0
        series[series_id] = {k: v for k, v in series_by_id[series_id].items()
                             if k not in ("id", "lessonIDs", "latestLessonAddedAt")}
        title = source_titles.get(document_id) or row["source"]["title"]
        if row["section"].casefold() != row["source"]["title"].casefold():
            title += "｜" + row["translated_section"].strip(" 。.")
        units = row["units"]
        level = min(9, 4 + max(len(re.findall(
            r"\b(?:because|although|while|whereas|which|who|unless|when|if)\b|[;:]",
            unit["english"], re.I)) for unit in units))
        entry = {"title": title, "series": series_id, "level": level}
        if key in holds:
            entry["hold"] = holds[key]
        else:
            number = used_titles[(series_id, title)] + 1
            used_titles[(series_id, title)] = number
            if number > 1:
                entry["title"] += f"（{number}）"
            occupancy[series_id] += 1
        lessons[key] = entry
    return {"series": series, "lessons": lessons}


def verify_registered(report, output):
    ids = {row["app_id"] for row in report["lessons"].values() if row["status"] == "included"
           and not row["app_id"].startswith(EXCLUDED_SOURCES) and row["app_id"] not in EXCLUDED_LESSONS}
    content = read_json(output / "collector-lessons.json", 128 * MIB)
    series = read_list(output / "lesson-series.json")
    membership = Counter(key for row in series for key in row["lessonIDs"] if key in ids)
    return ids <= {row["id"] for row in content["lessons"]} and all(membership[key] == 1 for key in ids)


def execute(pack, receipt, work, output):
    plan_path = work / "lesson-plan.json"
    selection_path = work / "translation-selection.json"
    translations = work / "deepl.json"
    drafts = work / "drafts"
    selection = work / "registration-selection.json"
    registration = work / "registration-report.json"
    completed = work / "completed.json"
    raw = pack / "raw"
    if completed.exists():
        result = read_json(completed, 128 * MIB)
        require(result["archive_sha256"] == receipt["archive_sha256"], "完了記録と出荷便が一致しません。")
        require(verify_registered(result["registration"], output), "教材と完了記録が一致しません。アプリ用JSONを確認してください。")
        return result, True

    print("分割と出荷元の確認", flush=True)
    if not plan_path.exists():
        run_tool("plan_collector_lessons.py", "--pack", pack, "--root", raw, "--output", plan_path)
    require(read_json(plan_path, 128 * MIB).get("archive_sha256") == receipt["archive_sha256"],
            "分割案と出荷便が一致しません。")
    if not selection_path.exists():
        write_json(selection_path, choose_lessons(plan_path, output))
    candidates = read_json(selection_path, 128 * MIB)
    result = {"archive_sha256": receipt["archive_sha256"], "excluded": len(candidates["held"]),
              "registration": {"lessons": {}, "included_sentences": 0}}
    if not candidates["lessons"]:
        write_json(completed, result)
        return result, False

    require(find_spec("spacy") and find_spec("en_core_web_sm"),
            "登録前のチャンク分割に必要な spaCy または en_core_web_sm がありません。")
    common = ("--pack", pack, "--raw", raw, "--plan", plan_path)
    print("DeepLで和訳。保存済みの和訳は再利用します。", flush=True)
    run_tool("translate_collector_readings.py", *common, "--selection", selection_path, "--output", translations,
             "--check-budget", "--workers", 4, "--batch-lessons", 8)
    translation_checkpoint = read_json(translations, 128 * MIB)
    translated_rows = translation_checkpoint["lessons"]
    translation_holds = translation_checkpoint.get("held", {})
    require(translated_rows.keys() | translation_holds.keys() == set(candidates["lessons"])
            and not translated_rows.keys() & translation_holds.keys(),
            "和訳済みと保留を合わせたレッスン一覧が翻訳対象と一致しません。")
    result["translation_held"] = len(translation_holds)
    if translation_holds:
        print(f"和訳がそろわない {len(translation_holds)} 本を保留。理由は {translations.name} に記録。", flush=True)
    if not translated_rows:
        write_json(completed, result)
        return result, False

    print("読み物の草案を作成", flush=True)
    if not (drafts / "progress.json").exists() or len(read_json(drafts / "progress.json", 128 * MIB)["lessons"]) != len(translated_rows):
        # Use an exact selection so a partial prior run can be resumed.
        selectors = [part for key in sorted(translated_rows) for part in ("--lesson", key)]
        run_tool("prepare_collector_lessons.py", "--pack", pack, "--plan", plan_path, "--reading-only",
                 "--dictionary-only", "--translations", translations, "--output", drafts, *selectors,
                 log=work / "draft.log", check=False)
    generated = read_json(drafts / "progress.json", 128 * MIB)["lessons"]
    require({f"{row['document_id']}:{row['lesson_id']}" for row in generated} == set(translated_rows),
            f"草案作成が途中で止まりました。{work / 'draft.log'}")
    print("英文・和訳を自動検査", flush=True)
    holds = {f"{row['document_id']}:{row['lesson_id']}": row["error"]
             for row in generated if row["status"] == "held"}
    for key, row in translated_rows.items():
        reason = review_translation(row)
        if reason:
            holds.setdefault(key, reason)
    if not selection.exists():
        write_json(selection, make_catalog(translated_rows, holds, raw, output))
    catalog = read_json(selection, 128 * MIB)
    require({key for key, row in catalog["lessons"].items() if row.get("hold")} == holds.keys(),
            "保存済みの採用結果が今回の検査と一致しません。")
    print("M4のPythonでチャンクを再分割し、検査通過分をアプリに登録", flush=True)
    with TemporaryDirectory(prefix=".registration-", dir=work) as temporary:
        new_report = Path(temporary) / registration.name
        run_tool("register_collector_readings.py", *common, "--translations", translations, "--drafts", drafts,
                 "--selection", selection, "--output", output, "--report", new_report, check=False)
        require(new_report.is_file(), "アプリ登録が完了しませんでした。")
        report = read_json(new_report, 128 * MIB)
    require(set(report["lessons"]) == set(translated_rows) and verify_registered(report, output),
            "同梱データと登録件数が一致しません。")
    write_json(registration, report)
    result["registration"] = report
    write_json(completed, result)
    return result, False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drive", type=Path)
    parser.add_argument("--inbox", type=Path, default=LOCAL_ROOT / "article-deliveries")
    parser.add_argument("--work-root", type=Path, default=ROOT / ".build/collector-import")
    parser.add_argument("--output", type=Path, default=ROOT / "content/output")
    args = parser.parse_args()
    try:
        print("M1の最新便を受信し、固定版原文と照合", flush=True)
        _, pack, receipt = import_delivery(args.drive or discover_drive(), args.inbox.expanduser().resolve())
        work = args.work_root.resolve() / receipt["archive_sha256"]
        work.mkdir(parents=True, exist_ok=True, mode=0o700)
        with (work / "run.lock").open("a+b") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result, reused = execute(pack, receipt, work, args.output.resolve())
        report = result["registration"]
        counts = Counter(row["status"] for row in report["lessons"].values())
        held = result["excluded"] + result.get("translation_held", 0) + counts["held"] + counts["format_error"]
        print("この便は処理済みです。" if reused else "処理完了。")
        print(f"受信 {receipt['articles']}記事・アプリ登録 {counts['included']}本・保留 {held}本")
        print(f"処理記録: {work}")
        return 0
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, sqlite3.Error,
            subprocess.CalledProcessError, zipfile.BadZipFile, zlib.error) as error:
        print(f"処理を中断しました。保存済みデータから再開できます。\n詳細: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
