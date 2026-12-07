"""Check that new Business terms have a glossary note at first use."""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOKEN = re.compile(r"[a-z]+(?:'[a-z]+)?")


def read_json(path):
    return json.loads((ROOT / path).read_text(encoding="utf-8"))


def tokens(text):
    return TOKEN.findall(text.replace("’", "'").casefold())


def validate():
    vocabulary = read_json("content/masters/vocabulary.json")
    standard_words = {word.casefold() for word in vocabulary["lemmas"] + vocabulary["supplementaryLemmas"]}
    word_forms = read_json("content/sources/business/word-forms.json")
    for form, lemma in word_forms.items():
        if lemma not in standard_words:
            raise ValueError(f"{form}: lemma {lemma} is outside NGSL")
    bundle = read_json("content/output/business-lessons.json")
    sentences = {sentence["id"]: sentence for sentence in bundle["sentences"]}

    for lesson in bundle["lessons"]:
        introduced_terms = set()
        for id in lesson["sentenceIDs"]:
            sentence = sentences[id]
            words = tokens(sentence["text"])
            notes = set()
            for note in sentence.get("vocabulary", []):
                term = tuple(tokens(note["term"]))
                if not term or not note["meaning"].strip() or term in introduced_terms or term in notes:
                    raise ValueError(f"{id}: invalid or repeated explanation for {note['term']}")
                if not any(tuple(words[i:i+len(term)]) == term for i in range(len(words))):
                    raise ValueError(f"{id}: explained term {note['term']} does not appear in the sentence")
                notes.add(term)
            introduced_terms.update(notes)
            covered = {
                i
                for term in introduced_terms
                for start in range(len(words))
                if tuple(words[start:start+len(term)]) == term
                for i in range(start, start + len(term))
            }
            for position, word in enumerate(words):
                if position not in covered and word_forms.get(word, word) not in standard_words:
                    raise ValueError(f"{id}: {word} needs a glossary note at first use")
    print(f"Checked NGSL words and first-use glossary notes in {len(sentences)} Business sentences")


if __name__ == "__main__":
    validate()
