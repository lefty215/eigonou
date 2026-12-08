#!/usr/bin/env python3
"""Run format checks and collect local semantic review findings for planned drafts."""

import argparse
import hashlib
import json
from pathlib import Path
from time import monotonic

from prepare_collector_lessons import (
    LocalEditor, MIB, is_japanese, json_digest, validate_question, write_json,
)
from receive_collector import read_json, require


REVIEW_VERSION = 1
QUIZ_PROMPT = """Check what the English passage says about each Japanese answer to the question.
Evaluate all three answers independently. Use 'supported' only when the passage answers the
specific question with the given answer, 'contradicted' when it contradicts it, and 'unclear'
when it is missing, only partly supported, or answers a different question. Include sentence
IDs in evidence. Do not guess from background knowledge. Give the reason briefly in Japanese."""
TRANSLATION_PROMPT = """Compare each English passage unit with its Japanese translation.
Report only differences that change what the passage says, such as a missing limitation,
wrong entity, reversed relationship, mistranslated term, or omitted action. Accept natural
paraphrases. Return an empty list when there is no material discrepancy. Give reasons in Japanese."""
EVIDENCE_IDS = {"type": "array", "items": {"type": "integer"}}
QUIZ_SCHEMA = {
    "type": "object", "required": ["choices"],
    "properties": {"choices": {
        "type": "array", "minItems": 3, "maxItems": 3,
        "items": {"type": "object", "required": ["verdict", "evidence_ids", "reason"],
                  "properties": {"verdict": {"type": "string", "enum": ["supported", "contradicted", "unclear"]},
                                 "evidence_ids": EVIDENCE_IDS, "reason": {"type": "string"}}}}},
}
TRANSLATION_SCHEMA = {
    "type": "object", "required": ["issues"],
    "properties": {"issues": {"type": "array", "items": {
        "type": "object", "required": ["id", "reason"],
        "properties": {"id": {"type": "integer"}, "reason": {"type": "string"}}}}},
}


def check_draft(draft, planned, *, reading_only=False):
    source, units = planned
    require(draft["source"] == source, "draft source differs from planned source")
    actual = draft["sentences"]
    require([(s["id"], s["english"]) for s in actual] == [(s["id"], s["english"]) for s in units],
            "draft English differs from the planned passage")
    require(all(is_japanese(s["translation"]) for s in actual), "missing Japanese translation")
    question = draft["question"]
    if reading_only:
        require(question is None, "reading-only draft contains a quiz")
        return
    choices = question["choices"]
    answer = question["correct_answer"]
    require(isinstance(choices, list) and len(choices) == 3 and type(answer) is int and 0 <= answer < 3,
            "invalid choices or answer index")
    validate_question({**question, "correct_choice": choices[answer],
                       "distractors": [choice for index, choice in enumerate(choices) if index != answer]}, actual)


def check_quiz_findings(review, ids):
    choices = review["choices"]
    require(len(choices) == 3, "check each choice in its original order")
    for choice in choices:
        refs = choice["evidence_ids"]
        require(choice["verdict"] in {"supported", "contradicted", "unclear"}
                and all(type(i) is int and i in ids for i in refs)
                and (choice["verdict"] == "unclear" or bool(refs))
                and is_japanese(choice["reason"]), "choice review requires valid evidence and a Japanese reason")


def check_translation_findings(review, ids):
    require(all(type(issue["id"]) is int and issue["id"] in ids and is_japanese(issue["reason"])
                for issue in review["issues"]), "translation review contains an invalid source ID or reason")


def review_draft(editor, draft, output):
    units = draft["sentences"]
    passage = [{"id": s["id"], "english": s["english"]} for s in units]
    ids = {s["id"] for s in units}
    question = draft["question"]
    flags = []
    choices, quiz_attempts = [], []
    if question is not None:
        # Hide the generated answer so the model must judge each choice from the passage.
        quiz = editor.generate(QUIZ_PROMPT, {"passage": passage, "question": question["question"],
                               "choices_in_order": question["choices"]}, QUIZ_SCHEMA,
                               lambda result: check_quiz_findings(result, ids), output / "quiz.json")
        choices, quiz_attempts = quiz["value"]["choices"], quiz["attempts"]
        supported = [index for index, choice in enumerate(choices) if choice["verdict"] == "supported"]
        if supported != [question["correct_answer"]]:
            flags.append("quiz_requires_review")
    translation = editor.generate(TRANSLATION_PROMPT,
                                  [{**s, "translation": u["translation"]} for s, u in zip(passage, units)],
                                  TRANSLATION_SCHEMA, lambda result: check_translation_findings(result, ids),
                                  output / "translation.json")
    translation_issues = translation["value"]["issues"]
    if translation_issues:
        flags.append("translation_requires_review")
    return {"flags": flags, "choices": choices, "translation_issues": translation_issues,
            "quiz_attempts": quiz_attempts, "translation_attempts": translation["attempts"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drafts", type=Path, required=True)
    parser.add_argument("--plan", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--model", default="gemma3:4b")
    args = parser.parse_args()
    drafts, plan_path, output = (p.expanduser().resolve() for p in (args.drafts, args.plan, args.output))
    settings = read_json(drafts / "settings.json")
    require(json_digest(plan_path) == settings.get("plan_sha256"), "drafts were made from a different lesson plan")
    plan = read_json(plan_path, 128 * MIB)
    planned = {(a["document_id"], g["sentences"][0]["id"]): (a["source"], g["sentences"])
               for a in plan["articles"] for g in a["candidates"] if not g["review_reasons"]}
    output.mkdir(parents=True, exist_ok=True, mode=0o700)
    editor = LocalEditor(args.model)
    reports = []
    started = monotonic()
    for path in sorted(drafts.glob("*/draft.json")):
        draft = read_json(path, MIB)
        key = (draft["document_id"], draft["lesson_id"])
        report = {"document_id": key[0], "lesson_id": key[1], "title": draft["title"]}
        try:
            require(key in planned, "draft is missing from the lesson plan")
            check_draft(draft, planned[key], reading_only=settings.get("reading_only") is True)
        except (ValueError, KeyError, TypeError) as error:
            report.update({"status": "format_error", "error": str(error)})
        else:
            cache_id = hashlib.sha256(json.dumps([REVIEW_VERSION, args.model, draft],
                                                 sort_keys=True).encode()).hexdigest()
            work = output / cache_id
            work.mkdir(exist_ok=True, mode=0o700)
            try:
                findings = review_draft(editor, draft, work)
            except (OSError, ValueError, KeyError, TypeError) as error:
                report.update({"status": "local_review_error", "error": str(error), "cache": cache_id})
            else:
                report.update({"status": "needs_editorial_review", "cache": cache_id, **findings})
        reports.append(report)
        print(json.dumps(report, ensure_ascii=False), flush=True)
    require(bool(reports), "no drafts to review")
    write_json(output / "review.json", {"model": args.model, "elapsed_seconds": round(monotonic() - started, 2),
                                        "drafts": reports})


if __name__ == "__main__":
    main()

