from pathlib import Path
import json
p=Path(__file__).resolve().parents[1]/"samples"
s=json.loads((p/"sentences.json").read_text()); stories=json.loads((p/"stories.json").read_text())
ids=set(); texts=set()
for x in s:
    assert x["id"] not in ids, x["id"]
    assert x["text"] not in texts, x["text"]
    assert " ".join(x["chunks"])==x["text"], x["id"]
    assert x["level"]>=1
    ids.add(x["id"]); texts.add(x["text"])
for story in stories:
    assert all(i in ids for i in story["sentenceIDs"])
    for q in story["questions"]:
        assert 0<=q["correctAnswer"]<len(q["choices"])
        assert len(set(q["choices"]))==len(q["choices"])
print(f"Structural checks passed: {len(s)} sentences, {len(stories)} stories")
# Does not validate linguistic quality, vocabulary or difficulty.
