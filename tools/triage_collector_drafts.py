#!/usr/bin/env python3
"""Route one local generation batch without sending drafts back for individual edits."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

from prepare_collector_lessons import MIB, WORD
from receive_collector import read_json, require, write_json
from review_collector_drafts import REVIEW_VERSION


def route(generated, review):
    if generated["status"] == "held":
        return "held", ["generation_failed", generated["error"]]
    require(generated["status"] == "needs_review", "unknown generation status")
    if review is None:
        return "held", ["quality_check_pending"]
    status = review["status"]
    if status == "format_error":
        return "rejected", ["format_error", review["error"]]
    if status == "local_review_error":
        return "held", ["local_review_error", review["error"]]
    require(status == "needs_editorial_review", "unknown review status")
    flags = review["flags"]
    if flags:
        return "held", flags
    return "pass_candidate", []


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drafts", type=Path, required=True, help="local generation output with progress.json")
    parser.add_argument("--review", type=Path, required=True, help="semantic review.json")
    parser.add_argument("--output", type=Path, required=True, help="write a batch decision JSON here")
    args = parser.parse_args()
    drafts, review_path, output = (path.expanduser().resolve()
                                   for path in (args.drafts, args.review, args.output))
    require(not output.is_relative_to(drafts) and output != review_path,
            "write the batch decision outside the input paths")
    generation = read_json(drafts / "progress.json", 128 * MIB)
    review = read_json(review_path, 128 * MIB)
    reviews = {(row["document_id"], row["lesson_id"]): row for row in review["drafts"]}
    require(len(reviews) == len(review["drafts"]), "duplicate review IDs")
    rows = []
    counts = Counter()
    for generated in generation["lessons"]:
        key = generated["document_id"], generated["lesson_id"]
        finding = reviews.get(key)
        draft = None
        if generated["status"] == "needs_review":
            draft = read_json(drafts / f"{key[0]}-{key[1]}" / "draft.json", MIB)
            require((draft["document_id"], draft["lesson_id"]) == key, "draft ID differs from batch record")
            if finding and finding["status"] != "format_error":
                cache_id = hashlib.sha256(json.dumps([REVIEW_VERSION, review["model"], draft],
                                                     sort_keys=True).encode()).hexdigest()
                require(finding["cache"] == cache_id, "review does not refer to this draft version")
        state, reasons = route(generated, finding)
        words = sum(len(WORD.findall(s["english"])) for s in draft["sentences"]) if draft else 0
        counts[state] += 1
        rows.append({"document_id": key[0], "lesson_id": key[1], "title": generated["title"],
                     "decision": state, "reasons": reasons, "english_words": words})
    summary = {"attempted": len(rows), **{k: counts[k] for k in ("pass_candidate", "held", "rejected")},
               "pass_candidate_words": sum(row["english_words"] for row in rows
                                           if row["decision"] == "pass_candidate")}
    output.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    write_json(output, {"policy": "screening_trial", "summary": summary, "lessons": rows})
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == "__main__":
    main()

