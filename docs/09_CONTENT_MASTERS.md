# 教材マスター仕様（v2で新設）
## 1. Level Master（15段階を暫定採用）
英語脳独自の英文処理難易度。CEFR・English Grammar Profile・構文複雑性研究を参考にするが、そのまま採用しない。Level定義表はdocs/02。
評価指標（目安。厳密な合格条件ではなく、レベル付けやレビュー時の参考に使う）：Word Count、Clause Count、Embedding Depth、Dependency Distance、主語と述語の間に挿入される修飾構造。
語彙難易度は全Level共通。難しい単語でLevelを上げてはならない。Level・Stage・Grammarは独立属性で、特定の文法を含むことだけでLevelを固定しない。
学術的に確立された順序ではない。各Level10文・計150文を試作し、難易度がおおむね上がっていくかを確認してから確定する。レベル間の差は厳密でなくてよく、指標に厳格な閾値は設けない方針。
levels.json 案：level, name, criterion, 例文, 指標の目安（任意）。
## 2. Vocabulary Master（NGSL採用決定）
NGSL 1.2（2,809語）＋補助語彙52語＝2,861語。必要に応じ例外語彙を追加。https://www.newgeneralservicelist.com/
既存のCSVを取得し（ngsl_original.csv）、教材生成・検証用JSON（vocabulary.json）へ変換。AIで語彙リストを作らない。
ルール：Level 1〜15で範囲共通。活用形・複数形は許容。基本動詞の多義的用法を積極的に使う。固有名詞・地名・人名・ジャンル固有の必要語は例外語彙（vocabulary_extra.json）で管理し、必要性に基づいて追加し無制限に増やさない。例外語彙の管理項目（語、種別、追加理由、対象Genre等）は案。
検証：トークン化→原形化（Lemmatization、spaCy等）→照合。未登録語は例外語彙か確認し、不許可なら修正・再生成。数字・複合語・短縮形の扱いは要定義。
アプリ同梱は必須ではない。NGSL 1.2の公式CSVを取得済み。配布条件と出典は content/masters/LICENSE.md を参照。旧 samples/vocabulary.json は説明用の仮データ。
## 3. Chunk Rule（意味単位分割を採用）
- 1チャンク2〜6語程度を目安（固定制限ではない）。単語数より意味のまとまりを優先。
- 冠詞と名詞、助動詞と動詞、前置詞とその目的語は原則分離しない。熟語・定型表現は一まとまり。
- 関係節・従属節は構文境界を意識して分割。語順を変えない。前から順に意味を積み上げられる分割にする。
例：I have a pen / that my father / gave me / when I was a student.
検証：全チャンクを順に連結し空白等を正規化した結果が原文と完全一致（プログラム）。意味的妥当性はAIレビューと人間の抜き取り。
chunk_rules.json はAIへの生成指示とレビュー基準として保持する案。
## 4. Category Master（基本構成決定）
Genre（現行試作）：Daily, Business, Story, Travel, Culture, History, Science, Technology, Education, Entertainment, Food, Agriculture, Art, Theory, Humor。
Verb初期候補：have, take, make, get, give, go, come, put, keep, do。
Preposition初期候補：in, on, at, to, for, of, with, by, from, about。
`categories.json` で定義と表示順を管理する。項目は `id`、`axis`（genre/verb/preposition）、`label`、`icon` と `japaneseLabel`（Genreのみ）。一文は複数のカテゴリに所属できる。Travelのサブ系統（Guide/Conversation）をカテゴリにするかは未定。
## 5. 用法マスター（整備方針決定・詳細未定）
無作為生成による用法の偏りを防ぐため、Vocabulary Masterとは別に verb_usages.json / preposition_usages.json を整備し、生成条件に組み込む。
管理項目案：Usage ID、対象単語、用法名、意味、構文パターン、代表例文。
take例：取る Take this pen. / 乗る Take a bus. / 撮影する Take a picture. / 休む Take a break. / 時間を要する It takes time. / 世話をする Take care of him. / 参加する Take part in the game. / 気楽にする Take it easy.
have/get/make/put等も主要な意味・熟語・定型表現を整理。前置詞は場所・時間・方向・手段・抽象的関係等。具体的な用法分類と生成数は未定。
## 6. Question Pattern Master（整備方針決定・詳細未定）
| Pattern | 評価対象 |
|---|---|
| Fact | 文章中の事実 |
| Cause and Effect | 因果関係 |
| Integration | 複数文にまたがる情報の統合 |
| Intention | 登場人物の行動意図 |
| Main Idea | 全体の主旨 |
| Inference | 文脈からの推論 |
| Sequence | 出来事の順序・展開 |
生成ルールはdocs/02。question_patterns.json案：id, name, 評価対象, 生成指示, レビュー基準。詳細と配分は未定。
## 7. 素材マスター（採用方針決定）
content/sources/ に保存。管理項目：Source ID、記事タイトル、テーマ、ジャンル、原文、出典URL、取得日時、リビジョン、ライセンス。生成後も教材→素材を追跡できるようにする。ライセンスはdocs/06。アプリ内での出典表示は可（決定）。表示に必要な項目（タイトル・URL・ライセンス）を同梱教材へ出力する。
## 決定状況
| 項目 | 状況 |
|---|---|
| Level Master | 15段階を暫定採用 |
| Vocabulary Master | NGSL採用決定 |
| Chunk Rule | 意味単位による分割を採用 |
| Category Master | 基本構成決定 |
| Wikipedia活用 | 採用方針決定 |
| Wikivoyage活用 | 採用方針決定 |
| 基本動詞・前置詞の用法マスター | 整備方針決定・詳細未定 |
| 理解度確認問題マスター | 整備方針決定・詳細未定 |
| Writingの複数正解 | 事前登録方式を採用する案 |
| 教材生成数 | 未確定 |
| 教材生成パイプライン | 基本方針決定・未検証 |
