"""Convert the two fixed NGSL 1.2 source files into the development vocabulary."""
import csv
import json
from pathlib import Path


def read_lemmas(path, *, header, count):
    with path.open(encoding="utf-8-sig", newline="") as source:
        rows = csv.reader(source)
        if header and next(rows, [None])[0] != "Lemma":
            raise ValueError(f"{path.name}: unexpected header")
        lemmas = [row[0].strip() for row in rows if row]
    if len(lemmas) != count or "" in lemmas or len(set(lemmas)) != count:
        raise ValueError(f"{path.name}: expected {count} distinct headwords")
    return lemmas


def main():
    masters = Path(__file__).resolve().parents[1] / "content" / "masters"
    core = read_lemmas(masters / "ngsl_original.csv", header=True, count=2809)
    supplementary = read_lemmas(masters / "ngsl_supplementary.csv", header=False, count=52)
    if set(core).intersection(supplementary):
        raise ValueError("Duplicate headwords across NGSL source files")
    output = {"version": "NGSL 1.2", "lemmas": core, "supplementaryLemmas": supplementary}
    (masters / "vocabulary.json").write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    print(f"Built vocabulary.json with {len(core) + len(supplementary)} headwords")


if __name__ == "__main__":
    main()
