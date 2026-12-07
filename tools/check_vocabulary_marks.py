#!/usr/bin/env python3
"""Check M1's vocabulary marks against a received, processed article pack."""

import argparse
import hashlib
import json
from pathlib import Path
import sys

from check_collector_handoff import ARTICLES, identity
from prepare_collector_lessons import contains_term, json_digest, text_key
from receive_collector import MIB, discover_drive, documents, read_json, regular_input, require, write_json

RETAINED = "intentionally_retained"
UNREVIEWED = "unreviewed_difficult_word"
PENDING = "ai_checked_needs_human_review"


def sha256_text(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def checked_sentences(trial):
    sentences = {}
    definitions = {}
    for row in trial["sentences"]:
        sid = row["id"]
        require(type(sid) is int and sid > 0 and sid not in sentences, "invalid or duplicate trial sentence ID")
        require(isinstance(row["english"], str) and row["english"].strip()
                and sha256_text(row["english"]) == row["english_sha256"], f"sentence {sid}: invalid English hash")
        sentences[sid] = row
        terms = set()
        require(isinstance(row["vocabulary_marks"], list) and row["vocabulary_marks"], "expected vocabulary marks")
        for mark in row["vocabulary_marks"]:
            term = text_key(mark["term"])
            require(term and term not in terms, f"sentence {sid}: blank or duplicate term")
            terms.add(term)
            status = mark["display_status"]
            require(status in (RETAINED, UNREVIEWED), f"sentence {sid}: unsupported vocabulary status")
            if status == UNREVIEWED:
                continue
            first = mark["first_sentence_id"]
            require(type(first) is int and 0 < first <= sid and type(mark["is_first_use"]) is bool
                    and mark["is_first_use"] == (first == sid)
                    and mark["annotation_status"] == PENDING
                    and contains_term(text_key(row["english"]), term), f"sentence {sid}: invalid retained term record")
            if mark["is_first_use"]:
                gloss = mark["gloss_en"]
                require(isinstance(gloss, str) and gloss.strip() and term not in definitions,
                        f"sentence {sid}: invalid or duplicate glossary definition")
                definitions[term] = sid
            else:
                require("gloss_en" not in mark, f"sentence {sid}: repeated use must link to its first appearance")
    for sid, row in sentences.items():
        for mark in row["vocabulary_marks"]:
            if mark["display_status"] == RETAINED:
                require(definitions.get(text_key(mark["term"])) == mark["first_sentence_id"],
                        f"sentence {sid}: missing or mismatched first-use reference")
    return sentences


def review_article(trial, article):
    trial_key = identity(trial["source"])
    require(trial_key == identity(article["source"]) and trial["source"]["permalink"] == article["source"]["permalink"],
            "trial source identity or fixed revision URL differs")
    rows = checked_sentences(trial)
    article_units = {s["id"]: s["english"] for l in article["lessons"] for s in l["sentences"]}
    mismatches = [sid for sid, row in rows.items() if sha256_text(article_units.get(sid, "")) != row["english_sha256"]]
    mismatched_ids = set(mismatches)
    accepted = []
    waiting = []
    for sid, row in rows.items():
        marks = []
        for mark in row["vocabulary_marks"]:
            shared = {"sentence_id": sid, "english_sha256": row["english_sha256"], **mark}
            if sid in mismatched_ids:
                waiting.append({**shared, "hold_reason": "english_text_mismatch",
                                "received_english_sha256": sha256_text(article_units[sid]) if sid in article_units else None})
            elif mark.get("first_sentence_id") in mismatched_ids:
                waiting.append({**shared, "hold_reason": "first_use_english_text_mismatch"})
            else:
                marks.append(mark)
        if marks:
            accepted.append({"id": sid, "english_sha256": row["english_sha256"], "vocabulary_marks": marks})
    return {
        "document_id": article["document_id"], "title": article["source"]["title"],
        "source": trial["source"], "sentence_text_basis": trial.get("sentence_text_basis"),
        "marked_sentences": len(rows), "matched_sentences": len(rows) - len(mismatches),
        "mismatched_sentence_ids": mismatches, "sentences": accepted, "held_marks": waiting,
    }


def check_trial(trial_path, pack):
    manifest = read_json(pack / "manifest.json")
    receipt = read_json(pack / "receipt.json")
    require(manifest.get("kind") == ARTICLES and receipt.get("outcome") == "structurally_verified",
            "article pack lacks a structural receipt")
    article_path = pack / "articles.jsonl"
    digest = json_digest(article_path)
    require(digest == manifest.get("articles_sha256"), "articles.jsonl hash mismatch")
    articles = {}
    for _, row in documents(article_path):
        key = identity(row["source"])
        require(key not in articles, "duplicate article source identity")
        articles[key] = row
    with regular_input(trial_path) as stream:
        data = stream.read(8 * MIB + 1)
    require(len(data) <= 8 * MIB, "trial JSON exceeds size limit")
    trial = json.loads(data)
    require(isinstance(trial, list) and trial, "expected a nonempty trial array")
    results = []
    seen = set()
    for row in trial:
        key = identity(row["source"])
        require(key not in seen and key in articles, "trial contains a duplicate or an unavailable source revision")
        seen.add(key)
        results.append(review_article(row, articles[key]))
    matched = [m for row in results for s in row["sentences"] for m in s["vocabulary_marks"]]
    held = [m for row in results for m in row["held_marks"]]
    return {
        "status": "needs_human_review", "trial_sha256": hashlib.sha256(data).hexdigest(),
        "articles_sha256": digest, "articles": results,
        "counts": {
            "articles": len(results),
            "sentences": sum(r["marked_sentences"] for r in results),
            "matched_sentences": sum(r["matched_sentences"] for r in results),
            "matched_first_use": sum(m.get("is_first_use") is True for m in matched),
            "matched_retained_occurrences": sum(m["display_status"] == RETAINED for m in matched),
            "matched_unreviewed_occurrences": sum(m["display_status"] == UNREVIEWED for m in matched),
            "held_retained_occurrences": sum(m["display_status"] == RETAINED for m in held),
            "held_unreviewed_occurrences": sum(m["display_status"] == UNREVIEWED for m in held),
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pack", type=Path, required=True)
    parser.add_argument("--trial", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    trial_path = args.trial or discover_drive() / "processed" / "pilot" / "vocabulary-marks-trial.json"
    report = check_trial(trial_path.expanduser(), args.pack.expanduser())
    if args.output:
        write_json(args.output.expanduser(), report)
    print(json.dumps(report["counts"], ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        sys.exit(str(error))
