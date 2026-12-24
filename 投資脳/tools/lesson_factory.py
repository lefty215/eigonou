#!/usr/bin/env python3
"""Build, inspect and publish offline [Toushinou] lesson packs."""
import argparse
import datetime
import hashlib
import html
import json
import os
from pathlib import Path
import random
import re
import subprocess
import sys
import tempfile
import unicodedata
from fractions import Fraction
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / "content/masters/curriculum.json"
BUNDLE = ROOT / "content/output/catalog.json"
RULES = {
    "return": "movement", "sequence": "movement",
    "fee": "comparison", "weight": "comparison",
    "limit": "judgment", "deadline": "judgment", "diversify": "judgment",
}
IDENTIFIER = re.compile(r"^[a-z0-9][a-z0-9-]*$")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def encoded(value):
    return (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode()


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(data)
            stream.close()
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def normalize(text):
    return re.sub(r"[^\w+−%.-]+", "", unicodedata.normalize("NFKC", text).casefold())


def number(value, unit):
    as_fraction = Fraction(value)
    if as_fraction.denominator == 1:
        return f"{as_fraction.numerator:,}{unit}"
    return f"{float(as_fraction):,.2f}".rstrip("0").rstrip(".") + unit


def options(answer, distractors, unit):
    result = [number(answer, unit)]
    for item in distractors:
        value = number(item, unit)
        if value not in result:
            result.append(value)
        if len(result) == 4:
            return result
    raise ValueError("4つの異なる選択肢を作れません")


def make_question(row):
    rule, *values = row
    sources = []
    if rule == "return":
        start, end = values
        require(start > 0 and end >= 0, "評価額の範囲外")
        rate = Fraction((end - start) * 100, start)
        require((rate * 100).denominator == 1, "答えを小数第2位までで表せません")
        conditions = [f"元の評価額は{start}万円。", f"期間末の評価額は{end}万円。入出金・費用なし。"]
        prompt = "元の評価額に対する損益率は？"
        choices = options(rate, [-rate, end - start, rate / 2, rate + 5, rate - 10], "％")
        explanation = f"評価額の差を元の評価額で割ります。({end} − {start}) ÷ {start} × 100 ＝ {choices[0]}。"
    elif rule == "sequence":
        start, first, second = values
        require(start > 0 and min(first, second) >= -100, "値動きの範囲外")
        middle = Fraction(start * (100 + first), 100)
        end = middle * (100 + second) / 100
        require((end * 100).denominator == 1, "答えを小数第2位までで表せません")
        conditions = [f"元の評価額は{start}万円。最初に{first:+}％変化した。", f"その直後の評価額から{second:+}％変化した。入出金・費用なし。"]
        prompt = "2回変化した後の評価額は？"
        choices = options(end, [Fraction(start * (100 + first + second), 100), middle, start, end + 5, end + 10, end + 15], "万円")
        explanation = f"1回目で{number(middle, '万円')}。2回目の変化率は、その時点の評価額に掛けます。結果は{choices[0]}です。"
    elif rule == "fee":
        start, profit, fee = values
        require(start > 0 and fee >= 0 and start + profit - fee >= 0, "費用ケースの範囲外")
        conditions = [f"元の評価額は{start}万円。費用控除前の損益は{profit:+}万円。", f"この期間に発生した費用は{fee}万円。入出金・税金なし。"]
        prompt = "費用控除後の評価額は？"
        end = start + profit - fee
        choices = options(end, [start + profit, start + profit + fee, start - fee, end + 10, end + 20], "万円")
        explanation = f"元の評価額に損益を反映してから費用を引きます。{start} ＋ ({profit}) − {fee} ＝ {choices[0]}。"
        sources = ["fees"]
    elif rule == "weight":
        weight, left, right = values
        require(0 < weight < 100 and min(left, right) >= -100, "配分ケースの範囲外")
        conditions = [f"開始時点の配分は資産Aが{weight}％、資産Bが{100 - weight}％。", f"同じ期間の損益率はAが{left:+}％、Bが{right:+}％。入出金・配分変更・費用なし。"]
        prompt = "資産全体の損益率は？"
        result = Fraction(weight * left + (100 - weight) * right, 100)
        choices = options(result, [Fraction(left + right, 2), left, right, result + 5, result - 5, result + 15], "％")
        explanation = f"開始時の比率で重み付けします。({weight} × {left} ＋ {100 - weight} × {right}) ÷ 100 ＝ {choices[0]}。"
        sources = ["allocation"]
    elif rule == "limit":
        cap, loss_a, loss_b = values
        require((loss_a <= cap) != (loss_b <= cap), "損失上限以内の案を1つにしてください")
        conditions = [f"あるケースでは、想定する下落時の損失上限を{cap}万円と決めた。上限ちょうども可。", f"同じ下落シナリオで、案Aの損失は{loss_a}万円、案Bの損失は{loss_b}万円。"]
        prompt = "提示した下落シナリオで、損失条件を満たす案は？"
        winner = "A" if loss_a <= cap else "B"
        choices = [f"案{winner}", "案B" if winner == "A" else "案A", "両方", "どちらも条件を満たさない"]
        explanation = f"案{winner}だけが{cap}万円以下です。この結果は提示されたシナリオについての比較です。"
        sources = ["allocation"]
    elif rule == "deadline":
        purpose, months, focus = values
        conditions = [f"{months}か月後に{purpose}の支払いがある。", "支払日の変更は難しく、手元の資金から支払う予定。"]
        prompt = "この資金の置き方を比較するとき、最初に確かめるべきことは？"
        choices = [focus, "過去1年の値上がり率が最も高かったか", "分配の回数が多いか", "数年先の期待収益が最も高いか"]
        explanation = "使う時期と必要額が決まっています。期限に間に合い、必要額を確保できるかという条件から比較します。"
        sources = ["allocation"]
    elif rule == "diversify":
        dimension, focus = values
        conditions = ["複数のファンドを持っている。", f"保有ファンド間で、投資先の{dimension}が似ているように見える。"]
        prompt = "同じ種類の値動きに偏っていないかを確認するには？"
        choices = [focus, "ファンドを保有している本数だけ", "ファンドの運用会社の数だけ", "各ファンドの過去1年の損益率だけ"]
        explanation = f"本数を数えるだけでは、投資先の重なりは分かりません。各ファンドの中身を見て、{dimension}の偏りを確認します。"
        sources = ["allocation"]
    else:
        raise ValueError(f"未登録の出題パターン: {rule}")
    # IDs are derived from the case, so moving a question to another sprint preserves progress.
    identity = "q-" + hashlib.sha256(encoded(row)).hexdigest()[:16]
    shuffled = choices.copy()
    random.Random(identity).shuffle(shuffled)
    return dict(id=identity, stage=RULES[rule], pattern=rule, conditions=conditions, prompt=prompt,
                choices=shuffled, correctIndex=shuffled.index(choices[0]), explanation=explanation, sources=sources)


def build(extra_paths):
    master = read(MASTER)
    sets = []
    for group in master["sets"]:
        questions = [make_question(row) for row in group["rows"]]
        sets.append(dict(id=group["id"], kind=group["kind"], title=group["title"],
                         stage=group.get("stage"), questions=questions))
    for path in extra_paths:
        sets.extend(read(path)["sets"])
    catalog = dict(schemaVersion=1, stages=master["stages"], sources=master["sources"], sets=sets)
    validate(catalog)
    return catalog


def validate(catalog):
    require(catalog["schemaVersion"] == 1, "未対応のスキーマ")
    stages = catalog["stages"]
    stage_ids = {stage["id"] for stage in stages}
    require(len(stages) == len(stage_ids) and stage_ids == set(RULES.values()), "ステージ定義が不正")
    for stage in stages:
        for key in ("title", "summary", "icon"):
            require(isinstance(stage[key], str) and stage[key].strip(), f"ステージ {key} が空です")
    source_ids = {source["id"] for source in catalog["sources"]}
    require(len(source_ids) == len(catalog["sources"]), "出典IDが重複")
    for source in catalog["sources"]:
        url = urlsplit(source["url"])
        require(url.scheme == "https" and url.hostname and source["title"].strip(), "出典にHTTPS URLと名称が必要")
    set_ids, question_ids, cases = set(), set(), set()
    for group in catalog["sets"]:
        group_id = group["id"]
        require(IDENTIFIER.fullmatch(group_id) and group_id not in set_ids, f"セットIDが不正または重複: {group_id}")
        set_ids.add(group_id)
        require(isinstance(group["title"], str) and group["title"].strip(), f"{group_id}: タイトルが空")
        questions = group["questions"]
        kind = group["kind"]
        if kind == "practice":
            require(group["stage"] in stage_ids and len(questions) == 10, f"{group_id}: 練習セットは同じStageの10問")
            require(all(q["stage"] == group["stage"] for q in questions), f"{group_id}: 練習Stageが混在")
        else:
            require(kind == "assessment" and group.get("stage") is None, f"{group_id}: 種別が不正")
            require(len(questions) == 2 * len(stages)
                    and all(sum(q["stage"] == stage for q in questions) == 2 for stage in stage_ids),
                    f"{group_id}: 実力チェックは各Stageから2問ずつ")
        for q in questions:
            qid = q["id"]
            require(IDENTIFIER.fullmatch(qid) and qid not in question_ids, f"問題IDが不正または重複: {qid}")
            question_ids.add(qid)
            require(RULES.get(q["pattern"]) == q["stage"], f"{qid}: 出題パターンとステージが不一致")
            text = [q["prompt"], q["explanation"], *q["conditions"], *q["choices"]]
            require(all(isinstance(item, str) and normalize(item) for item in text), f"{qid}: 空欄あり")
            require(isinstance(q["conditions"], list) and 1 <= len(q["conditions"]) <= 4, f"{qid}: 条件は1〜4個")
            require(isinstance(q["choices"], list) and len(q["choices"]) == 4
                    and len({normalize(choice) for choice in q["choices"]}) == 4, f"{qid}: 選択肢が不正")
            require(type(q["correctIndex"]) is int and 0 <= q["correctIndex"] < 4, f"{qid}: 正解位置が不正")
            require(isinstance(q["sources"], list) and set(q["sources"]) <= source_ids, f"{qid}: 出典が未登録")
            case = (normalize(q["prompt"]), tuple(sorted(map(normalize, q["conditions"]))))
            require(case not in cases, f"{qid}: 同じ問題が練習・実力チェックを含む教材内に重複")
            cases.add(case)
    return catalog


def preview(catalog, path):
    source_map = {source["id"]: source for source in catalog["sources"]}
    esc = html.escape
    sections = []
    for group in catalog["sets"]:
        items = []
        for q in group["questions"]:
            choices = "".join(f"<li>{esc(value)}{' ✓' if index == q['correctIndex'] else ''}</li>"
                              for index, value in enumerate(q["choices"]))
            conditions = "<br>".join(map(esc, q["conditions"]))
            sources = " ".join(f'<a href="{esc(source_map[key]["url"])}">{esc(source_map[key]["title"])}</a>'
                               for key in q["sources"])
            items.append(f"<article><small>{esc(q['id'])} / {esc(q['pattern'])}</small><p>{conditions}</p>"
                         f"<h3>{esc(q['prompt'])}</h3><ol>{choices}</ol><p>{esc(q['explanation'])}</p>{sources}</article>")
        label = "スプリント" if group["kind"] == "practice" else "実力チェック"
        sections.append(f"<section><h2>{esc(group['title'])}</h2><p>{label}・{len(items)}問</p>{''.join(items)}</section>")
    page = """<!doctype html><html lang="ja"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>投資脳 教材レビュー</title><style>body{max-width:780px;margin:32px auto;padding:0 18px;background:#f0f4f2;color:#142e28;font:16px/1.7 system-ui}article{background:white;border:1px solid #ccd9d1;padding:14px 20px;margin:10px 0;border-radius:12px}h3{margin:.5em 0}section{margin:38px 0}a{color:#166248}</style>
<h1>投資脳 教材レビュー</h1>""" + "".join(sections) + "</html>"
    write(path, page.encode())


def ollama_draft(model, stage, topic, destination):
    stage_patterns = [pattern for pattern, target in RULES.items() if target == stage]
    master = read(MASTER)
    topic = topic.strip()
    require(topic, "テーマが空です")
    stage_label = next(item["title"] for item in master["stages"] if item["id"] == stage)
    source_context = ", ".join(f"{source['id']} = {source['url']}" for source in master["sources"])
    prompt = (
        f"投資教育アプリのレビュー前の教材草案。架空の数値や状況で {stage_label} の練習10問を生成。テーマ: {topic}。"
        f"個別商品の推奨、税制・相場・利回りの予測は含めない。同じ問題の言い換えを避ける。"
        "JSONオブジェクトのみ。形式は "
        '{"sets":[{"id":"draft-...","kind":"practice","title":"...",'
        f'"stage":"{stage}",'
        '"questions":[{"id":"draft-q-...","stage":"<同じStage>","pattern":"<指定の型>",'
        '"conditions":["短い条件1","条件2"],"prompt":"問題","choices":["選択肢1","2","3","4"],'
        '"correctIndex":0,"explanation":"日本語の根拠","sources":[]}]}]}。'
        f"IDは英小文字・数字・ハイフン。利用可能なパターン: {', '.join(stage_patterns)}。"
        f"参考文献は内容に関係するもののIDだけ記録する。単なる架空の計算は出典なし可。登録済み出典: {source_context}。"
    )
    reply = subprocess.run(["ollama", "run", model, "--format", "json"], input=prompt, encoding="utf-8",
                           stdout=subprocess.PIPE, check=True, timeout=600)
    supplement = json.loads(reply.stdout)
    draft = dict(schemaVersion=1, stages=master["stages"], sources=master["sources"], sets=supplement["sets"])
    validate(draft)
    require(len(draft["sets"]) == 1 and draft["sets"][0]["kind"] == "practice"
            and draft["sets"][0]["stage"] == stage, "Ollamaの出力は指定Stageのスプリント1本が必要")
    write(destination, encoded(supplement))


def digest(value):
    return hashlib.sha256(encoded(value)).hexdigest()


def guard_output(path):
    require(path.resolve() != BUNDLE.resolve(), "同梱教材への書き込みにはpublishを使ってください")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    build_cmd = commands.add_parser("build")
    build_cmd.add_argument("--draft", action="append", default=[], type=Path)
    build_cmd.add_argument("--output", type=Path, required=True)
    preview_cmd = commands.add_parser("preview")
    preview_cmd.add_argument("candidate", type=Path)
    preview_cmd.add_argument("--output", type=Path, required=True)
    review_cmd = commands.add_parser("approve")
    review_cmd.add_argument("candidate", type=Path)
    review_cmd.add_argument("--reviewer", required=True)
    review_cmd.add_argument("--receipt", type=Path, required=True)
    publish_cmd = commands.add_parser("publish")
    publish_cmd.add_argument("candidate", type=Path)
    publish_cmd.add_argument("--receipt", type=Path, required=True)
    draft_cmd = commands.add_parser("ollama-draft")
    draft_cmd.add_argument("--model", required=True)
    draft_cmd.add_argument("--stage", choices=sorted(set(RULES.values())), required=True)
    draft_cmd.add_argument("--topic", required=True)
    draft_cmd.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.command == "ollama-draft":
        guard_output(args.output)
        ollama_draft(args.model, args.stage, args.topic, args.output)
        print(f"草案を保存: {args.output}")
        return
    if args.command == "build":
        guard_output(args.output)
        catalog = build(args.draft)
        write(args.output, encoded(catalog))
    else:
        catalog = validate(read(args.candidate))
        if args.command == "preview":
            guard_output(args.output)
            preview(catalog, args.output)
        elif args.command == "approve":
            guard_output(args.receipt)
            require(args.reviewer.strip(), "レビュー担当者を記入してください")
            write(args.receipt, encoded(dict(sha256=digest(catalog), reviewer=args.reviewer.strip(),
                                             reviewedAt=datetime.datetime.now(datetime.timezone.utc).isoformat())))
        elif args.command == "publish":
            receipt = read(args.receipt)
            require(receipt["sha256"] == digest(catalog) and receipt["reviewer"].strip(), "レビュー済みの教材と一致しません")
            require(all(any(group["kind"] == "practice" and group["stage"] == stage["id"] for group in catalog["sets"])
                        for stage in catalog["stages"]), "各Stageに練習セットが必要です")
            require(any(group["kind"] == "assessment" for group in catalog["sets"]), "実力チェックが必要です")
            write(BUNDLE, encoded(catalog))
    total = sum(len(group["questions"]) for group in catalog["sets"])
    print(f"{args.command}: {len(catalog['sets'])}セット / {total}問")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        print(f"教材処理エラー: {error}", file=sys.stderr)
        sys.exit(1)
