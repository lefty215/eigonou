#!/usr/bin/env python3
"""Split verified Collector articles into ordered lesson candidates and a review list."""

import argparse
from collections import Counter
from pathlib import Path
import re

from check_collector_handoff import VOCABULARY, check_handoff
from prepare_collector_lessons import json_digest
from receive_collector import documents, read_json, require, write_json


REFERENCE_HEADINGS = {"related pages", "related articles", "see also", "other pages"}
DEPENDENT_OPENING = re.compile(
    r"^(?:It|This|These|That|Those|They|Then|After this|But|However|Also|"
    r"Since then|At one extreme|At the other extreme|For example|Do this|Repeat|"
    r"In (?:some|other) areas|In some countries, it|If (?:it|they|these|those))\b"
    r"|\b(?:at this level|this algorithm|this method)\b", re.IGNORECASE,
)
LIST_LABEL = re.compile(r"^[A-Z][\w -]{1,24}\s+[—–-]\s+")
HEADING_FRAGMENT = re.compile(r"^[A-Z][A-Za-z -]{1,42}\([A-Za-z -]{2,30}\)$")
TERMS_THAT_NEED_CHECKING = re.compile(
    r"\b(?:a|an|the)\s+(?:a|an|the|he|she|it|they|we|you)\b", re.IGNORECASE
)


def split_section(units):
    """Prefer independent openings among complete, ordered partitions of two to five units."""
    size = len(units)
    best = {size: (0, 0)}
    for start in range(size - 2, -1, -1):
        choices = []
        for end in range(start + 2, min(start + 5, size) + 1):
            if end not in best:
                continue
            boundary_cost = 12 if end < size and DEPENDENT_OPENING.search(units[end]["english"]) else 0
            choices.append((best[end][0] + boundary_cost + 4 + abs(4 - (end - start)), end))
        if choices:
            best[start] = min(choices)
    require(0 in best, "section cannot be split into groups of two to five units")
    start = 0
    while start < size:
        end = best[start][1]
        yield units[start:end]
        start = end


def reasons_to_review(units):
    texts = [unit["english"].strip() for unit in units]
    reasons = []
    if DEPENDENT_OPENING.search(texts[0]):
        reasons.append("dependent_opening")
    if any(text.count("(") != text.count(")") for text in texts):
        reasons.append("unbalanced_parentheses")
    if sum(text.rstrip("\"'”’").endswith((".", "!", "?")) for text in texts) * 2 < len(texts):
        reasons.append("fragments_or_list")
    if any(LIST_LABEL.search(text) or HEADING_FRAGMENT.fullmatch(text) for text in texts):
        reasons.append("embedded_heading_or_label")
    if any(TERMS_THAT_NEED_CHECKING.search(text) for text in texts):
        reasons.append("unexpected_article_sequence")
    return reasons


def plan_article(article):
    source = article["source"]
    groups, excluded, held = [], [], []
    for section in article["lessons"]:
        units = [s for s in section["sentences"] if s["english"]]
        if section["title"].strip().casefold() in REFERENCE_HEADINGS:
            excluded.extend({"sentence_id": s["id"], "reason": "reference_section"} for s in units)
            continue
        if len(units) < 2:
            held.extend({"sentence_id": s["id"], "reason": "single_unit_section"} for s in units)
            continue
        for batch in split_section(units):
            groups.append({"section": section["title"], "source_lesson_id": section["id"],
                           "sentences": batch, "review_reasons": reasons_to_review(batch)})
    expected = [s["id"] for section in article["lessons"] for s in section["sentences"] if s["english"]]
    assigned = [s["id"] for group in groups for s in group["sentences"]]
    recorded = assigned + [item["sentence_id"] for item in excluded + held]
    require(assigned == sorted(assigned) and sorted(recorded) == expected,
            f"{source['title']}: a source unit was lost, repeated, or reordered")
    return {"document_id": article["document_id"], "source": source, "candidates": groups,
            "excluded": excluded, "held": held}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pack", type=Path, required=True, help="received article-inbox directory")
    parser.add_argument("--root", type=Path, required=True, help="verified raw Collector snapshot root")
    parser.add_argument("--output", type=Path, required=True, help="write the plan JSON here")
    args = parser.parse_args()
    pack, root, output = (path.expanduser().resolve() for path in (args.pack, args.root, args.output))
    require(not output.is_relative_to(pack) and not output.is_relative_to(root),
            "write the plan outside the received article and raw snapshot roots")
    verified = check_handoff(pack, root, VOCABULARY)
    require(verified["kind"] == "eigonou_review_articles" and all(row["source_verified"] for row in verified["articles"]),
            "the plan needs a verified fixed revision for every article")
    raw = pack / "articles.jsonl"
    latest = read_json(pack / "latest.json")
    require(latest["archive_sha256"] == verified["archive_sha256"]
            and latest["articles_sha256"] == json_digest(raw), "articles.jsonl does not match the verified handoff")
    articles = [plan_article(a) for _, a in documents(raw)]
    reviews = []
    counts = Counter()
    for article in articles:
        counts["excluded_units"] += len(article["excluded"])
        counts["held_units"] += len(article["held"])
        for candidate in article["candidates"]:
            units = candidate["sentences"]
            counts["candidates"] += 1
            counts["planned_units"] += len(units)
            reasons = candidate["review_reasons"]
            if reasons:
                reviews.append({"document_id": article["document_id"], "article": article["source"]["title"],
                                "section": candidate["section"], "sentence_ids": [s["id"] for s in units],
                                "reasons": reasons})
    summary = {"articles": len(articles), **counts, "flagged_candidates": len(reviews),
               "unflagged_candidates": counts["candidates"] - len(reviews)}
    output.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    write_json(output, {"format_version": 1, "status": "candidates_only",
                        "archive_sha256": verified["archive_sha256"], "summary": summary,
                        "review_list": reviews, "articles": articles})
    print(summary)


if __name__ == "__main__":
    main()

