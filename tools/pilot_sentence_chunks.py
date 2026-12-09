"""Compare offline sentence chunks against the bundled lesson data without rewriting it."""

import argparse
import json
import random
import re
from pathlib import Path
from time import perf_counter


SUBJECTS = {"nsubj", "nsubjpass", "csubj", "csubjpass"}
CLAUSES = {"relcl", "advcl", "ccomp", "acl"}
COMPLEMENTS = {"dobj", "obj", "attr", "acomp", "oprd", "xcomp"}
FUNCTION_WORDS = {"ADP", "AUX", "CCONJ", "DET", "PART", "SCONJ"}
LENGTH_COSTS = (0, 7, 2, 0, 0, 1, 4)
WORD = re.compile(r"\S+")


def load_chunk_parser():
    import spacy

    master = Path(__file__).resolve().parents[1] / "content/masters/chunk_rules.json"
    rules = json.loads(master.read_text())
    nlp = spacy.load("en_core_web_sm")
    phrases = []
    for phrase in rules["protected_phrases"]:
        tokens = nlp("They are " + phrase[3:])[1:] if phrase.startswith("be ") else nlp(phrase)
        phrases.append([{token.lower_, token.lemma_.lower()} for token in tokens])
    return nlp, phrases, rules["version"]


def split_sentence(doc, phrases):
    words = list(WORD.finditer(doc.text))
    if len(words) <= 5:
        return [doc.text]

    starts = {match.start(): index for index, match in enumerate(words)}
    end = len(words)
    blocked = set()
    scores = {}

    def protect(first, last):
        blocked.update(index for offset, index in starts.items() if first.idx < offset <= last.idx)

    def prefer(token, score):
        index = starts.get(token.idx)
        if index:
            scores[index] = max(scores.get(index, -8), score)

    phrase_tokens = [token for token in doc if not token.is_space]
    for phrase in phrases:
        for index in range(len(phrase_tokens) - len(phrase) + 1):
            last = index + len(phrase) - 1
            span = phrase_tokens[index:last + 1]
            if all(word.lower_ in forms or word.lemma_.lower() in forms for word, forms in zip(span, phrase)):
                protect(span[0], span[-1])
                if last + 1 < len(phrase_tokens):
                    prefer(phrase_tokens[last + 1], 3)

    for entity in doc.ents:
        if entity.label_ in {"PERSON", "ORG", "GPE", "LOC", "PRODUCT", "WORK_OF_ART", "QUANTITY"} and len(entity) <= 6:
            protect(entity[0], entity[-1])

    for token in doc:
        left, right = token.left_edge, token.right_edge
        if token.dep_ in {"aux", "auxpass", "neg"} and 0 < token.head.i - token.i <= 4:
            protect(token, token.head)
        if token.lower_ == "to" and token.dep_ == "aux" and token.head.dep_ == "xcomp":
            verb, modal = token.head, token.head.head
            if (modal.lemma_ == "have" and modal.i < token.i < verb.i
                    and all(t.is_space for t in doc[modal.i + 1:token.i])):
                protect(modal, verb)
        modifies_noun = token.pos_ in {"DET", "NUM"} or (token.dep_ == "poss" and token.pos_ == "PRON")
        if modifies_noun and 0 < token.head.i - token.i <= 3:
            protect(token, token.head)
        if token.dep_ == "compound" and token.head.i == token.i + 1:
            protect(token, token.head)
        if token.dep_ in SUBJECTS and right.i + 1 < len(doc):
            if left.i and left.i < token.head.i:
                prefer(left, 6 if doc[left.i - 1].text == "," else 1)
            if right.i - left.i >= 2:
                prefer(doc[right.i + 1], 4)
        if token.dep_ in CLAUSES or token.dep_ in COMPLEMENTS:
            prefer(left, 4)
        if token.dep_ == "prep":
            prefer(token, 4 if token.head.pos_ in {"NOUN", "PROPN"} else 2)
        if token.dep_ == "conj" and left.i > 0:
            previous = doc[left.i - 1]
            prefer(previous if previous.dep_ == "cc" else left, 3)
        if token.i and doc[token.i - 1].text in {",", ";", ":"}:
            prefer(token, 6)
        if token.i and doc[token.i - 1].pos_ in FUNCTION_WORDS:
            index = starts.get(token.idx)
            if index and index not in scores:
                scores[index] = -13
        if token.is_punct and token.text not in {"(", "[", "“"}:
            index = starts.get(token.idx)
            if index:
                blocked.add(index)

    # Use short groups when there is a reasonable boundary. Longer protected spans may survive.
    costs = [0] + [float("inf")] * end
    previous = [0] * (end + 1)
    for stop in range(1, end + 1):
        if stop in blocked:
            continue
        for start in range(stop):
            size = stop - start
            length_cost = LENGTH_COSTS[size] if size <= 6 else 9 + 3 * (size - 7) ** 2
            boundary_cost = 0 if stop == end else 5 - scores.get(stop, -5)
            cost = costs[start] + length_cost + boundary_cost
            if cost < costs[stop]:
                costs[stop], previous[stop] = cost, start

    offsets = [len(doc.text)]
    stop = previous[end]
    while stop:
        offsets.append(words[stop].start())
        stop = previous[stop]
    offsets.append(0)
    offsets.reverse()
    return [doc.text[a:b] for a, b in zip(offsets, offsets[1:])]


def metrics(rows, field):
    lengths = [[len(chunk.split()) for chunk in row[field]] for row in rows]
    sizes = [size for sentence in lengths for size in sentence]
    return {"chunks": len(sizes), "mean_words": round(sum(sizes) / len(sizes), 2),
            "over_six_words": sum(size > 6 for size in sizes),
            "sentences_over_six_words": sum(max(sentence) > 6 for sentence in lengths),
            "one_word": sizes.count(1), "max_words": max(sizes)}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("content", type=Path)
    cli.add_argument("--exclude-ids", type=Path, required=True, help="JSON array of IDs already in the baseline")
    cli.add_argument("--exclude-source", action="append", default=[], help="Source ID prefix already used for design")
    cli.add_argument("--output", type=Path, required=True)
    args = cli.parse_args()
    if args.content.resolve() == args.output.resolve():
        cli.error("output must be separate from the bundled lesson data")

    baseline = set(json.loads(args.exclude_ids.read_text()))
    candidates = [s for s in json.loads(args.content.read_text())["sentences"]
                  if s["id"].startswith("collector-") and s["id"] not in baseline
                  and not s["sourceID"].startswith(tuple(args.exclude_source))]
    if len(candidates) < 100:
        cli.error("fewer than 100 eligible sentences")
    sample = random.Random(20261208).sample(candidates, 100)
    nlp, phrases, rule_version = load_chunk_parser()
    start = perf_counter()
    rows = []
    for sentence, doc in zip(sample, nlp.pipe(s["text"] for s in sample)):
        after = split_sentence(doc, phrases)
        if "".join(after) != sentence["text"] or not all(chunk.strip() for chunk in after):
            raise ValueError(f"Invalid chunk reconstruction for {sentence['id']}")
        rows.append({"id": sentence["id"], "source": sentence["sourceID"], "english": sentence["text"],
                     "before": sentence["chunks"], "after": after})
    summary = {"rule_version": rule_version, "sample": len(rows), "source_count": len({r['source'] for r in rows}),
               "elapsed_seconds": round(perf_counter() - start, 3), "ollama_calls": 0,
               "exact_reconstructions": len(rows), "before": metrics(rows, "before"), "after": metrics(rows, "after")}
    args.output.write_text(json.dumps({"summary": summary, "sentences": rows}, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
