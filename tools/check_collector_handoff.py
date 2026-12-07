#!/usr/bin/env python3
"""Check an M1 draft handoff against a verified local Collector snapshot."""

import argparse
from collections import Counter
from contextlib import closing
import hashlib
import json
from pathlib import Path
import re
import stat
import sys
import tempfile
import zipfile
import zlib

from receive_collector import (
    IDENTITY, LINE_LIMIT, LOCAL_ROOT, MIB, copy_and_hash, current_receipt,
    discover_drive, documents, read_json, regular_input, require, utc_now, valid_digest, write_json,
)


DRAFTS = "eigonou_drafts"
PILOT = "eigonou_article_pilot"
ARTICLES = "eigonou_review_articles"
MEMBERS = {
    DRAFTS: {"manifest.json": 64 * 1024, "drafts.jsonl": 128 * MIB},
    PILOT: {"manifest.json": 64 * 1024, "article.json": 64 * MIB, "question-inputs.json": 32 * MIB},
    ARTICLES: {"manifest.json": 64 * 1024, "articles.jsonl": 128 * MIB,
               "question-inputs.jsonl": 32 * MIB},
}
PAYLOAD_HASHES = {
    DRAFTS: {"drafts.jsonl": "drafts_sha256"},
    PILOT: {"article.json": "article_sha256"},
    ARTICLES: {"articles.jsonl": "articles_sha256", "question-inputs.jsonl": "question_inputs_sha256"},
}
VOCABULARY = Path(__file__).resolve().parents[1] / "content/masters/vocabulary.json"
MARKS_MEMBER = "vocabulary-marks.jsonl"
MARKS_HASH = "vocabulary_marks_sha256"


def package_members(latest):
    members = MEMBERS[latest["kind"]]
    if latest["kind"] == ARTICLES and MARKS_HASH in latest:
        return {**members, MARKS_MEMBER: 32 * MIB}
    return members


def read_package(folder, temporary):
    latest = read_json(folder / "latest.json")
    kind = latest.get("kind")
    require(kind in MEMBERS and latest.get("status") == "needs_review",
            "latest.json: unsupported handoff kind or status")
    require(type(latest.get("format_version")) is int
            and latest["format_version"] == (2 if kind == DRAFTS else 1),
            "latest.json: unsupported handoff version")
    payload_hashes = PAYLOAD_HASHES[kind]
    if kind == ARTICLES and MARKS_HASH in latest:
        require(latest.get("vocabulary_marks_text_basis") == "shipped_final_english",
                "article vocabulary marks must refer to the shipped English")
        payload_hashes = {**payload_hashes, MARKS_MEMBER: MARKS_HASH}
    require(all(valid_digest(latest.get(key)) for key in (*payload_hashes.values(), "archive_sha256")),
            "latest.json: invalid SHA-256")
    if kind == DRAFTS:
        name = f"eigonou-drafts-{latest['drafts_sha256']}.zip"
    elif kind == PILOT:
        name = f"eigonou-article-pilot-{latest['article_sha256'][:24]}.zip"
    else:
        name = latest.get("archive")
        require(isinstance(name, str) and re.fullmatch(r"eigonou-articles-[0-9a-f]{24}\.zip", name),
                "latest.json: invalid articles archive filename")
    require(latest.get("archive") == name, "latest.json: invalid archive filename")
    local_archive = temporary / name
    with regular_input(folder / name) as source, local_archive.open("xb") as destination:
        actual, _ = copy_and_hash(source, destination, 128 * MIB)
    require(actual == latest["archive_sha256"], "ZIP SHA-256 mismatch; Drive may still be syncing")
    limits = package_members(latest)
    with zipfile.ZipFile(local_archive) as archive:
        members = archive.infolist()
        require(len(members) == len(limits) and {m.orig_filename for m in members} == limits.keys(),
                "ZIP contains an unexpected or duplicate member")
        for member in members:
            require(stat.S_IFMT(member.external_attr >> 16) in (0, stat.S_IFREG)
                    and not (member.external_attr & 0x10) and not (member.flag_bits & 1)
                    and member.file_size <= limits[member.filename], "ZIP contains an unsafe member")
        for member in members:
            with archive.open(member) as source, (temporary / member.filename).open("xb") as destination:
                actual, size = copy_and_hash(source, destination, limits[member.filename])
            require(size == member.file_size, "ZIP member size mismatch")
            if key := payload_hashes.get(member.filename):
                require(actual == latest[key], f"{member.filename}: payload SHA-256 mismatch")
    manifest = read_json(temporary / "manifest.json")
    require(manifest == {key: value for key, value in latest.items() if key != "archive_sha256"},
            "ZIP manifest disagrees with latest.json")
    return latest


def identity(source):
    require(isinstance(source["source_id"], str) and bool(source["source_id"])
            and type(source["page_id"]) is int and source["page_id"] > 0
            and isinstance(source["revision_id"], str) and bool(source["revision_id"])
            and valid_digest(source["content_hash"]), "invalid source identity")
    return tuple(source[field] for field in IDENTITY)


def load_originals(root, handoffs, *, allow_missing=False):
    receipt = current_receipt(root)
    if receipt is None and allow_missing:
        return {}
    require(receipt and valid_digest(receipt.get("archive_sha256")),
            "no verified Collector snapshot; receive raw sources first")
    source_file = root / "snapshots" / receipt["archive_sha256"] / "documents.jsonl"
    needed = {identity(row["source"]) for row in handoffs}
    found = {}
    for _, row in documents(source_file):
        key = tuple(row[field] for field in IDENTITY)
        if key in needed:
            require(hashlib.sha256(row["original_text"].encode()).hexdigest() == row["content_hash"],
                    "local source text hash mismatch")
            found[key] = row
    require(allow_missing or found.keys() == needed,
            f"{len(needed - found.keys())} source revisions missing; verify the matching raw snapshot")
    return found


def check_source(source, original):
    for field in ("permalink", "source_url", "license", "attribution"):
        require(source[field] == original[field], f"source {field} differs from the verified snapshot")


def check_location(location, original):
    start, end = location["raw_start"], location["raw_end"]
    require(type(start) is int and type(end) is int and 0 <= start < end <= len(original["original_text"])
            and location["revision_url"] == original["permalink"], "invalid source range or revision URL")
    return start


def check_lesson(lesson, question_input):
    sentences = lesson["sentences"]
    require(isinstance(sentences, list) and sentences, "lesson has no sentences")
    ids = [s["id"] for s in sentences]
    require(all(type(i) is int and i > 0 for i in ids) and sorted(set(ids)) == ids,
            "sentence IDs are duplicated or out of order")
    require(question_input["title"] == lesson["title"]
            and question_input["sentences"] == [{k: s[k] for k in ("id", "english")} for s in sentences],
            "question input does not match its lesson")
    sizes = []
    for s in sentences:
        chunks = s["chunks"]
        require(isinstance(chunks, list) and chunks
                and all(isinstance(chunk, str) and chunk.strip() for chunk in chunks)
                and "".join(chunks) == s["english"], f"sentence {s['id']}: chunks do not reconstruct the English")
        sizes.extend(len(chunk.split()) for chunk in chunks)
    return {"title": lesson["title"], "units": len(ids), "chunks": len(sizes),
            "chunks_over_six_words": sum(size > 6 for size in sizes), "longest_chunk_words": max(sizes)}


def check_drafts(handoffs, originals):
    reports = []
    for row in handoffs:
        source = row["source"]
        original = originals[identity(source)]
        check_source(source, original)
        draft = row["draft"]
        require(draft["questions"] == [], "v2 handoff must leave question generation pending")
        facts = draft["facts"]
        ids = [fact["id"] for fact in facts]
        require(bool(ids) and all(type(i) is int and i > 0 for i in ids) and len(set(ids)) == len(ids),
                "draft has missing or duplicate fact IDs")
        for fact in facts:
            check_location(fact["evidence"], original)
        for sentence in draft["sentences"]:
            references = sentence["fact_ids"]
            require(bool(references) and set(references) <= set(ids),
                    f"sentence {sentence['id']}: missing or unknown fact ID")
        q = row["question_generation"]
        require(q["status"] == "pending_cloud", "expected pending_cloud question generation")
        report = check_lesson(draft, q["input"])
        report.update(draft_key=row["draft_key"], facts=len(facts),
                      vocabulary_high_load=row["validation"]["program"]["vocabulary_profile"]["high_load"])
        reports.append(report)
    return reports


def check_pilot(article, inputs, original, latest):
    check_source(article["source"], original)
    lessons = article["lessons"]
    require(len(lessons) == len(inputs) == latest["lessons"], "pilot lesson count mismatch")
    require([item["id"] for item in lessons] == list(range(1, len(lessons) + 1)),
            "pilot lesson IDs are missing or out of order")
    units = [unit for lesson in lessons for unit in lesson["sentences"]]
    require([unit["id"] for unit in units] == list(range(1, latest["units"] + 1)),
            "pilot sentence IDs are missing, duplicated, or out of order")
    ranges = [check_location(unit, original) for unit in units]
    require(ranges == sorted(ranges), "pilot source ranges do not preserve source order")
    reports = []
    for lesson, question_input in zip(lessons, inputs):
        require(lesson["id"] == question_input["lesson_id"], "question input lesson ID mismatch")
        reports.append(check_lesson(lesson, question_input))
    return reports


def check_article_marks(path, articles):
    from check_vocabulary_marks import RETAINED, UNREVIEWED, review_article

    remaining = {identity(article["source"]): article for article in articles}
    counts = Counter()
    for _, mark_row in documents(path):
        key = identity(mark_row["source"])
        require(key in remaining, "vocabulary marks: duplicate or unknown source revision")
        report = review_article(mark_row, remaining.pop(key))
        require(report["sentence_text_basis"] == "shipped_final_english" and not report["held_marks"],
                f"vocabulary marks: mismatched shipped English for {report['title']}")
        counts["articles"] += 1
        counts["sentences"] += report["matched_sentences"]
        for sentence in report["sentences"]:
            counts.update(mark["display_status"] for mark in sentence["vocabulary_marks"])
    require(not remaining, "vocabulary marks: article coverage differs from the pack")
    return {"articles": counts["articles"], "sentences": counts["sentences"],
            "retained_occurrences": counts[RETAINED], "unreviewed_occurrences": counts[UNREVIEWED]}


def check_articles(latest, temporary, root, vocabulary_sha):
    articles = [row for _, row in documents(temporary / "articles.jsonl")]
    require(type(latest.get("articles")) is int and len(articles) == latest["articles"] > 0,
            "article count mismatch")
    inputs = {}
    for _, row in documents(temporary / "question-inputs.jsonl"):
        pair = (row["document_id"], row["lesson_id"])
        require(pair not in inputs, "duplicate question input")
        inputs[pair] = row
    require(type(latest.get("lessons")) is int and latest["lessons"] > 0,
            "invalid lesson count")
    originals = load_originals(root, articles, allow_missing=True)
    seen_sources = set()
    reports = []
    for article in articles:
        source = article["source"]
        key = identity(source)
        require(key not in seen_sources, "duplicate article source")
        seen_sources.add(key)
        require(all(isinstance(source[field], str) and source[field].strip()
                    for field in ("title", "source_url", "permalink", "attribution"))
                and isinstance(source["license"], dict)
                and all(isinstance(source["license"].get(field), str) and source["license"][field].strip()
                        for field in ("text", "url")), "article source metadata is incomplete")
        require(article["settings"]["vocab_sha256"] == vocabulary_sha
                and article["settings"]["questions"] is False, "unexpected article generation settings")
        original = originals.get(key)
        if original:
            check_source(source, original)
        lesson_ids = []
        unit_ids = []
        ranges = []
        omitted = 0
        report = []
        for lesson in article["lessons"]:
            lesson_id = lesson["id"]
            lesson_ids.append(lesson_id)
            units = []
            for sentence in lesson["sentences"]:
                unit_ids.append(sentence["id"])
                start, end = sentence["raw_start"], sentence["raw_end"]
                require(type(start) is int and type(end) is int and 0 <= start < end
                        and sentence["revision_url"] == source["permalink"], "invalid source coordinates")
                ranges.append(start)
                if original:
                    check_location(sentence, original)
                if not sentence["english"]:
                    require(not sentence["chunks"] and isinstance(sentence.get("omitted"), str)
                            and sentence["omitted"].strip(), "unexplained empty sentence")
                    omitted += 1
                else:
                    require(not sentence.get("omitted"), "omitted sentence contains English")
                    units.append(sentence)
            report.append(check_lesson({**lesson, "sentences": units},
                                       inputs.pop((article["document_id"], lesson_id))))
        require(lesson_ids and all(type(i) is int and i > 0 for i in lesson_ids)
                and lesson_ids == sorted(set(lesson_ids)), "missing or unordered lesson IDs")
        require(unit_ids and unit_ids == list(range(1, len(unit_ids) + 1))
                and ranges == sorted(ranges), "article unit IDs or source ranges are out of order")
        reports.append({"title": source["title"], "lessons": len(report), "units": len(unit_ids) - omitted,
                        "omitted": omitted, "source_verified": original is not None,
                        "chunks_over_six_words": sum(r["chunks_over_six_words"] for r in report),
                        "longest_chunk_words": max(r["longest_chunk_words"] for r in report)})
    require(not inputs and sum(r["lessons"] for r in reports) == latest["lessons"],
            "lesson and question-input counts disagree")
    result = {"outcome": "structurally_verified", "human_review_required": True,
              "archive_sha256": latest["archive_sha256"], "kind": ARTICLES,
              "articles": reports, "lessons": latest["lessons"],
              "units": sum(r["units"] for r in reports)}
    if MARKS_HASH in latest:
        result["vocabulary_marks"] = check_article_marks(temporary / MARKS_MEMBER, articles)
    return result


def save_article_receipt(temporary, inbox, latest, report):
    target = inbox / latest["archive_sha256"]
    if target.is_dir():
        receipt = read_json(target / "receipt.json")
        require(receipt.get("archive_sha256") == latest["archive_sha256"], "existing inbox receipt differs")
        return target
    staged = temporary / "received"
    staged.mkdir(mode=0o700)
    for name in (*package_members(latest), latest["archive"]):
        (temporary / name).rename(staged / name)
        (staged / name).chmod(0o400)
    write_json(staged / "latest.json", latest, mode=0o400)
    write_json(staged / "receipt.json", {**report, "received_at_utc": utc_now()}, mode=0o400)
    try:
        staged.rename(target)
    except OSError:
        if not target.is_dir() or read_json(target / "receipt.json").get("archive_sha256") != latest["archive_sha256"]:
            raise
    return target


def check_handoff(folder, root, vocabulary, *, articles_inbox=None):
    if articles_inbox is not None:
        articles_inbox.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.TemporaryDirectory(prefix="eigonou-handoff-", dir=articles_inbox) as temp:
        temporary = Path(temp)
        latest = read_package(folder, temporary)
        vocabulary_sha = hashlib.sha256(vocabulary.read_bytes()).hexdigest()
        if articles_inbox is not None:
            require(latest["kind"] == ARTICLES, "only reviewed article packs can be staged in the article inbox")
        if latest["kind"] == ARTICLES:
            report = check_articles(latest, temporary, root, vocabulary_sha)
            if articles_inbox is not None:
                report["saved_to"] = str(save_article_receipt(temporary, articles_inbox, latest, report))
            return report
        if latest["kind"] == DRAFTS:
            rows = [row for _, row in documents(temporary / "drafts.jsonl")]
            require(type(latest.get("drafts")) is int and len(rows) == latest["drafts"] > 0, "draft count mismatch")
            draft_keys = {row["draft_key"] for row in rows}
            require(len(draft_keys) == len(rows) and all(map(valid_digest, draft_keys)), "invalid or duplicate draft key")
        else:
            rows = [read_json(temporary / "article.json", MEMBERS[PILOT]["article.json"])]
            require(rows[0]["document_id"] == latest["document_id"], "pilot document ID mismatch")
            require(all(type(latest.get(key)) is int and latest[key] > 0 for key in ("lessons", "units")),
                    "invalid pilot lesson or unit count")
        require(all(row["settings"]["vocab_sha256"] == vocabulary_sha for row in rows),
                "handoff used a different vocabulary master")
        originals = load_originals(root, rows)
        if latest["kind"] == DRAFTS:
            reports = check_drafts(rows, originals)
        else:
            with regular_input(temporary / "question-inputs.json") as stream:
                inputs = json.load(stream)
            require(isinstance(inputs, list), "pilot question inputs must be an array")
            reports = check_pilot(rows[0], inputs, originals[identity(rows[0]["source"])], latest)
        return {
            "outcome": "structurally_verified",
            "human_review_required": True,
            "archive_sha256": latest["archive_sha256"],
            "kind": latest["kind"],
            "units": sum(r["units"] for r in reports),
            "lesson_unit_distribution": dict(sorted(Counter(r["units"] for r in reports).items())),
            "chunks_over_six_words": sum(r["chunks_over_six_words"] for r in reports),
            "longest_chunk_words": max(r["longest_chunk_words"] for r in reports),
            "lessons": reports,
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--pilot", action="store_true", help="check the pilot subdirectory")
    mode.add_argument("--articles", action="store_true", help="check the articles subdirectory")
    mode.add_argument("--handoff", type=Path, help="check a specific handoff folder")
    parser.add_argument("--root", type=Path, default=LOCAL_ROOT, help="local verified Collector snapshot root")
    parser.add_argument("--vocabulary", type=Path, default=VOCABULARY)
    parser.add_argument("--save-articles-to", type=Path, metavar="INBOX")
    args = parser.parse_args()
    try:
        folder = args.handoff or (discover_drive() / "processed" / ("pilot" if args.pilot else
                                                                  "articles" if args.articles else ""))
        inbox = args.save_articles_to.expanduser() if args.save_articles_to else None
        result = check_handoff(folder.expanduser(), args.root.expanduser(), args.vocabulary.expanduser(),
                               articles_inbox=inbox)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (OSError, ValueError, TypeError, AttributeError, KeyError, EOFError, zipfile.BadZipFile, zlib.error) as error:
        print(f"Handoff check failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
