#!/usr/bin/env python3
"""Register selected dictionary-only Collector lessons in the app's bundled content."""

import argparse
import fcntl
import json
from pathlib import Path
from time import monotonic
from urllib.parse import parse_qs, urlencode, urlsplit, urlunsplit

from check_collector_handoff import check_location, check_source, identity, load_originals
from prepare_collector_lessons import json_digest, load_deepl_translations, planned_lessons
from receive_collector import MIB, documents, read_json, regular_input, require, valid_digest, write_json
from review_collector_drafts import check_draft

ROOT = Path(__file__).resolve().parents[1]
SOURCE_HOSTS = {
    "enwiki": ("en.wikipedia.org", "英語版Wikipediaの寄稿者"),
    "simplewiki": ("simple.wikipedia.org", "Simple English Wikipediaの寄稿者"),
    "enwikivoyage": ("en.wikivoyage.org", "英語版Wikivoyageの寄稿者"),
}


def read_list(path):
    with regular_input(path) as stream:
        data = stream.read(128 * MIB + 1)
    require(len(data) <= 128 * MIB, f"{path.name}: size limit exceeded")
    rows = json.loads(data)
    require(isinstance(rows, list), f"{path.name}: expected a JSON array")
    return rows


def app_source(source):
    site, publisher = SOURCE_HOSTS[source["source_id"]]
    fixed = urlsplit(source["permalink"])
    revision = str(source["revision_id"])
    page = str(source["page_id"])
    digest = source["content_hash"]
    require(fixed.scheme == "https" and fixed.netloc == site and fixed.path == "/w/index.php"
            and revision.isdecimal() and page.isdecimal() and valid_digest(digest)
            and parse_qs(fixed.query).get("oldid") == [revision], "invalid fixed revision or source identity")
    license_url = urlsplit(source["license"]["url"])
    require(license_url.scheme == "https" and license_url.netloc == "creativecommons.org"
            and license_url.path.startswith("/licenses/by-sa/4.0/")
            and source["license"]["text"] and source["attribution"], "unsupported license or missing attribution")
    return {
        "id": f"collector-{source['source_id']}-{page}-{revision}-{digest[:16]}",
        "title": source["title"], "publisher": publisher, "section": f"（固定版 {revision}・抜粋）",
        "url": source["permalink"], "license": "CC BY-SA 4.0", "licenseURL": source["license"]["url"],
        "attribution": source["attribution"], "contentHash": digest,
        "references": [{"title": "記事の編集履歴・寄稿者",
                        "url": urlunsplit(("https", site, fixed.path, urlencode({"curid": page, "action": "history"}), ""))}],
    }


def app_sentences(draft, units, source_id, genre, level):
    output = []
    for row, unit in zip(draft["sentences"], units):
        chunks = [part.strip() for part in unit["chunks"]]
        require(chunks and all(chunks) and "".join(unit["chunks"]) == row["english"]
                and " ".join(" ".join(chunks).split()) == " ".join(row["english"].split()),
                f"sentence {row['id']}: chunks differ from English")
        require(not row["notes"], f"sentence {row['id']}: unexpected generated notes")
        inherited = {**row.get("first_use_notes_en", {}), **row.get("first_use_notes", {})}
        require(all(row.get(field, {}) == unit.get(field, {})
                    for field in ("first_use_notes_en", "first_use_notes")), "inherited notes differ from source")
        output.append({
            "id": f"{source_id}-s{row['id']:03}", "text": row["english"], "translation": row["translation"],
            "chunks": chunks, "level": level, "genres": [genre], "verbs": [], "prepositions": [], "grammar": [],
            "explanation": "", "sourceID": source_id, "standalone": False,
            "vocabulary": [{"term": term, "meaning": meaning} for term, meaning in inherited.items()],
        })
    return output


def merge(rows, additions, *, series=False):
    positions = {row["id"]: i for i, row in enumerate(rows)}
    require(len(positions) == len(rows), "existing content contains duplicate IDs")
    for item in additions:
        index = positions.get(item["id"])
        if index is None:
            positions[item["id"]] = len(rows)
            rows.append(item)
            continue
        stored = rows[index]
        if series:
            require({key: value for key, value in item.items() if key != "lessonIDs"}
                    == {key: value for key, value in stored.items() if key != "lessonIDs"},
                    f"series metadata changed for {item['id']}")
            stored["lessonIDs"] = list(dict.fromkeys(stored["lessonIDs"] + item["lessonIDs"]))
        else:
            require(stored == item, f"content changed for already registered ID {item['id']}")


def register(args):
    started = monotonic()
    settings = read_json(args.drafts / "settings.json")
    receipt = read_json(args.pack / "receipt.json")
    manifest = read_json(args.pack / "manifest.json")
    payload = args.pack / "articles.jsonl"
    plan = read_json(args.plan, 128 * MIB)
    require(receipt.get("outcome") == "structurally_verified"
            and manifest.get("kind") == "eigonou_review_articles"
            and plan.get("status") == "candidates_only"
            and plan.get("archive_sha256") == receipt.get("archive_sha256")
            and json_digest(args.plan) == settings.get("plan_sha256")
            and json_digest(payload) == manifest.get("articles_sha256") == settings.get("article_digest")
            and settings.get("dictionary_only") is True and settings.get("reading_only") is True,
            "drafts do not match the verified article pack and plan")
    planned = planned_lessons([article for _, article in documents(payload)], plan)
    translated, translation_digest = load_deepl_translations(args.translations, planned)
    require(translation_digest == settings.get("deepl_translations_sha256"), "DeepL input changed since drafting")
    originals = load_originals(args.raw, [planned[key][0] for key in translated])

    catalog = read_json(args.selection, 128 * MIB)
    genres = {row["id"] for row in read_list(ROOT / "content/masters/categories.json")
              if row["axis"] == "genre"}
    entries = catalog["lessons"]
    require({f"{doc}:{first}" for doc, first in translated} == entries.keys(),
            "each translated lesson must have a registration or hold decision")
    series = {key: {**item, "id": key, "lessonIDs": []} for key, item in catalog["series"].items()}
    content_file = args.output / "collector-lessons.json"
    series_file = args.output / "lesson-series.json"
    app_content = read_json(content_file, 128 * MIB)
    app_series = read_list(series_file)
    existing_ids = {row["id"] for row in app_content["lessons"]}
    report = {"lessons": {}}
    new_ids = []
    sources = {}
    app_lessons = []
    app_units = []
    for key in sorted(translated):
        doc, first = key
        selector = f"{doc}:{first}"
        entry = entries[selector]
        article, lesson = planned[key]
        units = lesson["sentences"]
        draft = read_json(args.drafts / f"{doc}-{first}" / "draft.json")
        try:
            check_draft(draft, (article["source"], units), reading_only=True)
            require((draft["document_id"], draft["lesson_id"]) == key
                    and all(row["translation"] == translated[key][str(row["id"])] for row in draft["sentences"]),
                    "lesson ID or saved translation changed")
            source = app_source(article["source"])
            original = originals[identity(article["source"])]
            check_source(article["source"], original)
            for unit in units:
                check_location(unit, original)
            group = series[entry["series"]]
            level = entry["level"]
            require(type(level) is int and 1 <= level <= 15 and group["genreID"] in genres and entry["title"].strip(),
                    "invalid title, genre, or syntax level")
            sentences = app_sentences(draft, units, source["id"], group["genreID"], level)
        except (ValueError, KeyError, TypeError) as error:
            report["lessons"][selector] = {"status": "format_error", "reason": str(error)}
            continue
        if entry.get("hold"):
            report["lessons"][selector] = {"format": "passed", "status": "held", "reason": entry["hold"]}
            continue
        lesson_id = f"{source['id']}-reading-{first:03}"
        require(sources.setdefault(source["id"], source) == source, "conflicting app source ID")
        app_units.extend(sentences)
        app_lessons.append({"id": lesson_id, "title": entry["title"], "sourceID": source["id"],
                            "sentenceIDs": [row["id"] for row in sentences], "questions": []})
        group["lessonIDs"].append(lesson_id)
        if lesson_id not in existing_ids:
            new_ids.append(lesson_id)
        report["lessons"][selector] = {"format": "passed", "status": "included", "app_id": lesson_id}
    merge(app_content["sources"], sources.values())
    merge(app_content["sentences"], app_units)
    merge(app_content["lessons"], app_lessons)
    merge(app_series, [row for row in series.values() if row["lessonIDs"]], series=True)
    if read_json(content_file, 128 * MIB) != app_content:
        write_json(content_file, app_content, mode=0o644)
    if read_list(series_file) != app_series:
        write_json(series_file, app_series, mode=0o644)
    report.update(newly_registered=len(new_ids), included_sentences=len(app_units),
                  seconds=round(monotonic() - started, 3))
    write_json(args.report, report)
    print(f"{len(new_ids)} new lessons, {len(app_units)} included sentences")
    return 1 if any(row["status"] == "format_error" for row in report["lessons"].values()) else 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("pack", "raw", "plan", "translations", "drafts", "selection", "output", "report"):
        parser.add_argument("--" + name, type=Path, required=True)
    args = parser.parse_args()
    lock_path = ROOT / ".build" / "collector-registration.lock"
    lock_path.parent.mkdir(exist_ok=True)
    with lock_path.open("a+b") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        raise SystemExit(register(args))
