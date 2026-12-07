"""Fetch pinned Wikivoyage sections and package authored lessons for the app."""

import argparse
import json
import re
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "content/sources/wikivoyage"
OUTPUT = ROOT / "content/output"
APP_BUNDLE = OUTPUT / "wikivoyage-lessons.json"
SITE = "https://en.wikivoyage.org"
LICENSE = "CC BY-SA 4.0"
LICENSE_URL = "https://creativecommons.org/licenses/by-sa/4.0/"


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def json_text(data):
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def write_json(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, encoding="utf-8", mode="w", delete=False) as output:
        temporary = Path(output.name)
        try:
            output.write(json_text(data))
            output.close()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def parse_revision(revision):
    params = urlencode(dict(action="parse", oldid=revision, prop="tocdata|revid|wikitext",
                            format="json", formatversion=2, maxlag=5))
    request = Request(
        f"{SITE}/w/api.php?{params}",
        headers={"User-Agent": "EigonouContent/0.1 (offline educational content preparation)"},
    )
    for attempt in range(3):
        try:
            with urlopen(request, timeout=25) as response:
                data = json.load(response)
        except HTTPError as error:
            if error.code not in (429, 503) or attempt == 2:
                raise
            retry_after = error.headers.get("Retry-After", "")
            delay = int(retry_after) if retry_after.isdigit() else 15 * (attempt + 1)
            if delay > 60:
                raise
        else:
            if "parse" in data:
                return data["parse"]
            error = data.get("error", {})
            if error.get("code") != "maxlag" or attempt == 2:
                raise ValueError(f"MediaWiki parse failed for revision {revision}: {error}")
            delay = 15 * (attempt + 1)
        time.sleep(max(1, delay))


def section_text(article, anchor):
    sections = article["tocdata"]["sections"]
    matches = [(index, section) for index, section in enumerate(sections)
               if section["anchor"] == anchor and section["fromTitle"] == article["title"]]
    require(len(matches) == 1, f"{article['title']}: section {anchor} missing or ambiguous")
    index, section = matches[0]
    start = section["codepointOffset"]
    end = next((later["codepointOffset"] for later in sections[index+1:]
                if later["tocLevel"] <= section["tocLevel"] and later["codepointOffset"] is not None), None)
    text = article["wikitext"][start:end]
    require(text.startswith("=") and text.strip(), f"{article['title']}: invalid section boundary")
    return section["line"], text


def fetch_sources():
    archive = SOURCES / "snapshots.json"
    sources = index_ids(read_json(archive), "source") if archive.exists() else {}
    added = 0
    for entry in read_json(SOURCES / "catalog.json"):
        revision = entry["revision"]
        source_id = f"wv-{entry['id']}-{revision}"
        section_url = f"{SITE}/w/index.php?oldid={revision}#{quote(entry['section'])}"
        if source_id in sources:
            saved = sources[source_id]
            require(saved["url"] == section_url and saved["title"] == entry["title"],
                    f"{source_id}: use a distinct catalog ID for a different section")
            continue
        article = parse_revision(revision)
        require(article["title"] == entry["title"] and article["revid"] == revision,
                f"Unexpected article or version for revision {revision}")
        heading, wikitext = section_text(article, entry["section"])
        sources[source_id] = dict(
            id=source_id, title=entry["title"], section=heading,
            revision=revision, url=section_url, license=LICENSE, licenseURL=LICENSE_URL,
            retrievedAt=datetime.now(timezone.utc).isoformat(timespec="seconds"), wikitext=wikitext,
        )
        added += 1
        write_json(archive, list(sources.values()))
    print(f"Fetched {added} new Wikivoyage sections. {len(sources)} pinned sections in the archive")


def index_ids(records, name):
    ids = {record["id"]: record for record in records}
    require(len(ids) == len(records), f"Duplicate {name} ID")
    return ids


def build_lessons(check):
    snapshots = index_ids(read_json(SOURCES / "snapshots.json"), "source")
    drafts = read_json(SOURCES / "lessons.json")
    legacy_lessons = read_json(OUTPUT / "lessons.json")
    legacy_sentences = read_json(OUTPUT / "lesson-sentences.json") + read_json(ROOT / "samples/sentences.json")
    legacy_questions = [question for group in legacy_lessons + read_json(ROOT / "samples/stories.json")
                        for question in group["questions"]]
    categories = read_json(ROOT / "content/masters/categories.json")
    category_ids = {axis: {item["id"] for item in categories if item["axis"] == axis}
                    for axis in ("verb", "preposition")}
    lessons, sentences, questions = [], [], []
    used_source_ids = set()
    for draft in drafts:
        lesson_id = draft["id"]
        source_id = draft["sourceID"]
        require(source_id in snapshots, f"{lesson_id}: missing pinned source {source_id}")
        require(re.fullmatch(r"guide-[a-z0-9-]+", lesson_id), f"{lesson_id}: invalid guide ID")
        require(draft["title"].strip(), f"{lesson_id}: missing title")
        used_source_ids.add(source_id)

        items = draft["sentences"]
        require(len(items) >= 2, f"{lesson_id}: a lesson needs multiple sentences")
        ids = []
        for item in items:
            sentence_id = item["id"]
            require(sentence_id.startswith(f"{lesson_id}-"), f"{lesson_id}: unexpected sentence ID {sentence_id}")
            require(item["chunks"] and all(chunk.strip() for chunk in item["chunks"]),
                    f"{sentence_id}: empty English chunk")
            require(type(item["level"]) is int and 1 <= item["level"] <= 15, f"{sentence_id}: invalid difficulty")
            require(item["translation"].strip() and item["explanation"].strip(), f"{sentence_id}: missing Japanese text")
            require(set(item["verbs"]) <= category_ids["verb"] and set(item["prepositions"]) <= category_ids["preposition"],
                    f"{sentence_id}: unknown category tag")
            ids.append(sentence_id)
            sentences.append(dict(item, text=" ".join(item["chunks"]), genres=["travel"],
                                  standalone=False, sourceID=source_id))

        require(draft["questions"], f"{lesson_id}: no comprehension questions")
        for question in draft["questions"]:
            question_id = question["id"]
            choices = question["choices"]
            answer = question["correctAnswer"]
            evidence = question["evidenceSentenceIDs"]
            require(question_id.startswith(f"{lesson_id}-"), f"{lesson_id}: unexpected question ID {question_id}")
            require(question["question"].strip() and question["explanation"].strip(),
                    f"{question_id}: missing question or explanation")
            require(len(choices) >= 2 and len({choice.strip() for choice in choices}) == len(choices)
                    and all(choice.strip() for choice in choices)
                    and type(answer) is int and 0 <= answer < len(choices), f"{question_id}: invalid choices or answer")
            require(evidence and set(evidence) <= set(ids), f"{question_id}: evidence must be in the lesson")
            questions.append(question)
        lessons.append(dict(id=lesson_id, title=draft["title"], sourceID=source_id,
                            sentenceIDs=ids, questions=draft["questions"]))

    index_ids(legacy_lessons + lessons, "lesson")
    index_ids(legacy_sentences + sentences, "sentence")
    index_ids(legacy_questions + questions, "question")
    credit_fields = ("id", "title", "section", "revision", "url", "license", "licenseURL")
    sources = [{key: source[key] for key in credit_fields}
               for source in snapshots.values() if source["id"] in used_source_ids]
    bundle = dict(sources=sources, lessons=lessons, sentences=sentences)
    if check:
        require(APP_BUNDLE.read_text(encoding="utf-8") == json_text(bundle), "App bundle does not match lesson drafts")
    else:
        write_json(APP_BUNDLE, bundle)
    print(f"Validated {len(lessons)} Wikivoyage lessons, {len(sentences)} sentences, {len(questions)} questions")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("fetch", "build", "check"))
    args = parser.parse_args()
    if args.command == "fetch":
        fetch_sources()
    else:
        build_lessons(check=args.command == "check")
