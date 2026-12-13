# 教材生成工場
素材取得・AI生成・検証はすべて開発時に行い、アプリには完成JSONのみ同梱する。マスターの詳細はdocs/09。
## 生成元（採用方針決定）
すべてをAIのゼロからの創作にする必要はない。既存の公開情報を取得し、英語脳の語彙・構文・チャンクルールに合わせて教材化する。
| Genre | 主な生成元 |
|---|---|
| Daily | AIによるオリジナル英文 |
| Travel | Wikivoyage・Wikipedia・AI |
| Business | 企業・産業の解説は決算説明資料を中心に、会話は場面を創作 |
| Culture | Wikipedia・Simple English Wikipedia |
| Science | Wikipedia・Simple English Wikipedia |
| History | Wikipedia・Simple English Wikipedia |
| Story | AIによる創作・著作権切れの文学作品 |
Simple English Wikipedia（https://simple.wikipedia.org/）を優先的な素材候補とする。APIまたはデータダンプで記事を取得し素材マスターに保存。一つの記事から複数Levelの単文教材やStage 4長文教材を生成する。
Travelは Travel Guide（観光地・交通・食事・宿泊・買い物・文化・地理などをWikivoyage https://en.wikivoyage.org/ 等の公開情報から）と Travel Conversation（空港・ホテル・飲食店等、AIオリジナル中心）の2系統。日本の47都道府県や世界の主要都市をテーマに展開できる。

## Businessの企業・産業解説

企業の公式決算説明資料を起点に、一社の例から業界の仕組みが分かる問いを立てる。アシックスの用途別の商品、パランティアの政府機関向けと民間企業向けの事業、NVIDIAのデータセンター向け事業が題材候補。資料名・対象期・ページや節を記録する。数値を使う場合は対象期間と単位を明記し、実績と会社による見通しを区別する。

本文はNGSLを中心に書き、題材に必要な範囲外の語は、レッスン内で初めて出る文の解説にその文脈での意味を載せる。企業名・製品名・略語も、本文を理解するために必要なものには短い説明を付ける。標準語彙に含まれる語でも専門的な意味で使う場合は、必要に応じて補足する。

試作3本は `content/output/business-lessons.json` に収録。`python3 tools/validate_business_lessons.py` で、教材に出た活用形を照合用の対応表で原形に戻し、NGSLに照合する。照合できない語は初出文の語彙解説で確認する。新しい活用形を使う場合は `content/sources/business/word-forms.json` の対応表に登録する。

## パイプライン（基本方針決定・未検証）
1. Wikipedia・Wikivoyage等から素材を取得する。
2. 素材マスターに保存する（Source ID、記事タイトル、テーマ、ジャンル、原文、出典URL、取得日時、リビジョン、ライセンス）。
3. Level・Genre・Verb・Preposition・Usage等の生成条件を指定する。全組合せを強制すると不自然になるため不足カテゴリ・不足用法を優先。
4. AIで英文・日本語訳・チャンク・解説・タグを生成する。小バッチ（20〜50件、仮）。ID・条件・プロンプト版・モデル・生成日時・素材IDを制作側で記録。
5. プログラムで形式・語彙（Vocabulary Master照合）・構文・重複・チャンク連結・参照・選択肢範囲を検証する。
6. AIで自然さ・翻訳・構文難易度・意味分割・事実関係をレビューする。不合格は修正または再生成。
7. Writingの許容解を生成・検証する。
8. Stage 4の場合は理解度確認問題を生成・検証する（AIレビューを重点的に）。
9. 人間による抜き取り確認と難易度校正。
10. 合格した教材をマスターJSON（content/output）に保存する。
11. iOS・Androidアプリへ共通の教材データとして取り込む。

## Wikivoyage観光地解説の試作

英語版Wikivoyageの観光地記事を単位に仕込む。`content/sources/wikivoyage/catalog.json` に記事名・版番号・節のアンカーを登録する。版番号は記事の固定リンクから取得する。

1. `python3 tools/build_wikivoyage_lessons.py fetch` で指定の節をまとめて取得する。取得済みの版・節は再利用する。記事1件の取得が終わるごとに原文・取得日時・ライセンスを `snapshots.json` に保存する。一時的なアクセス制限で停止した場合、次回は未取得分から再開できる。
2. テーマが分かるだけの事実を選び、英文、和訳、意味のチャンク、解説、確認テストを `lessons.json` にまとめる。文数と問題数は題材に合わせる。学習の反復に使う表現や英文は、別のレッスンでも再利用できる。それぞれの文には固有のIDを付け、問題の根拠にした文IDを記録する。営業時間・運賃など変わりやすい情報を採用する場合は別途確認する。
3. `python3 tools/build_wikivoyage_lessons.py build` で一括検証し、`content/output/wikivoyage-lessons.json` を出力する。`check` で再生成結果と同梱ファイルが一致するか検証できる。

試作は白川郷・宮島・姫路の3本から始め、奈良・日光・金沢・箱根・別府・倉敷・鳥取・宇治・神戸・尾道の10本を追加した。アプリは開発時に作成したJSONを使用する。確認テストの回答後に記事の固定リンクとライセンスを表示する。この教材本文はWikivoyageの要点を教材用に再構成したもので、CC BY-SA 4.0で提供する。取得した原文はアプリに同梱しない。英文の作成、事実照合、問題の自然さと正解の一意性の確認は編集工程で行う。
## M4でのCollector受信

M1はGoogle Driveの `マイドライブ/EigonouCollector` にスナップショットを書き出す。M4の `tools/receive_collector.py` は同期フォルダを自動検出する。同名のフォルダが複数ある場合は `--drive` でM4の実パスを指定する。Python 3.9以上と標準ライブラリで動く。

- 正本は `~/Library/Application Support/EigonouCollector/snapshots/<archive SHA-256>/` に保存する。ZIP・DB・原文のハッシュ、SQLiteの整合性、件数、JSONLとDBのメタデータを検証し、成功後に `current.json` を原子的に更新する。後工程は `current.json` にあるハッシュをもとに読み取り専用の正本を開く。
- `status.json` に直近の確認結果と現在有効な受信情報を記録し、`receiver.log` に履歴を残す。`current.json` の `received_at_utc` が最後に受信した時刻。ZIPが揃わないときや検証に失敗したときは、次回の実行で再試行し、現在の正本を保持する。
- 将来の後工程は `enqueue` を明示的に実行して `ready` だけを別の `processing.sqlite3` に取り込む。複合キーは `source_id`、`page_id`、`revision_id`、`content_hash`。出典・版・ライセンス・帰属情報は、各候補が参照する受信済みJSONLに保持する。`held` は正本に残る。候補は未レビューで、品質確認や公開許可を意味しない。

受信はM4のローカル時刻で毎日9時に設定する。ログイン中にスリープしていた場合は、launchdが復帰後に繰り延べて実行する。スリープ中やログアウト中は受信できない。初回や手動での再確認には、下記コマンドを使う。

```sh
/usr/bin/python3 -B "$HOME/Library/Application Support/EigonouCollector/receiver.py" receive
cat "$HOME/Library/Application Support/EigonouCollector/status.json"
tail -n 20 "$HOME/Library/Application Support/EigonouCollector/receiver.log"
launchctl print "gui/$(id -u)/jp.eigonou.collector-receiver"
```

別のMacで設定する場合は、プロジェクト直下で以下を実行する。`install` はローカルの実行ファイルとplistを書き込む。すでに登録済みの設定を更新するときは、旧設定を `launchctl bootout` してから再登録する。

```sh
/usr/bin/python3 -B tools/receive_collector.py install --hour 9
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/jp.eigonou.collector-receiver.plist"
launchctl kickstart "gui/$(id -u)/jp.eigonou.collector-receiver"
```

このM4では対話実行での受信は成功した。launchdからはmacOSのファイルプロバイダへのアクセス制御により拒否された。権限を確認する場合は、macOSの「プライバシーとセキュリティ → ファイルとフォルダ」で、ログ上の実行元であるXcodeのGoogle Driveへのアクセスを確認し、`kickstart` と `status.json` で再検証する。

### M1の通常便をデスクトップから取り込む

デスクトップの「英語脳・教材取り込み」をダブルクリックすると、`tools/run_collector_import.py` が受信と原文照合、短いレッスンへの分割、DeepLでの和訳、英文・和訳の自動検査、M4のPythonによるチャンク再分割、アプリ同梱JSONへの登録を順に実行する。和訳がそろわないレッスンは、和訳を確認できなかった文IDや見出しの有無を `deepl.json` の `held` に記録して保留し、通過分は登録へ進む。DeepLの残り枠の不足や通信エラーで中断した場合は、保存済みの和訳と保留判定を再利用して未処理分から再開する。

`tools/import_collector_delivery.py` が検証した便は `~/Library/Application Support/EigonouCollector/article-deliveries/<加工済みZIPのSHA-256>/` に保存する。後工程に渡す加工パックのパスは保存先そのもの、原文のパスは保存先の `raw/`。途中の記録と保留理由はプロジェクトの `.build/collector-import/<加工済みZIPのSHA-256>/` に残る。完了済みの便を再実行すると登録・保留件数を表示する。

自動検査では分割時の確認印、抜粋にない図や文断片、和訳の年・数値の欠落、文ID・原文・出典との不一致などを保留する。登録結果は次のアプリビルドに含まれる。

## M4で短いレッスンの候補を一括作成する

`tools/plan_collector_lessons.py` に受信済みの記事パックと、対応する固定版原文の受信先を渡すと、節ごとに短い分割案を作る。試験では2〜5単位を使い、前の文脈への依存が疑われる位置を避ける。関連記事の節と単独では分割できない単位には理由を記録する。

```sh
python3 -B tools/plan_collector_lessons.py \
  --pack "$article_pack" --root "$verified_raw_root" \
  --output .build/stage3/lesson-plan.json
```

`review_list` に確認印の付いた案の文IDと理由を出す。印のない案も確認前の候補として扱う。受信した123記事の試験では、対象2,501単位を、候補602本に含む2,379単位、関連記事89単位、単独で保留した33単位に記録した。初回は170本に確認印が付き、同じ入力で再実行した出力は一致した。冠詞の異常な連続を検出するルールを追加した後は171本に印が付き、残る431本は確認印なし。印のない案にも英文の破損や話題の切り替わりがあり、採用判定と採用にかかる時間は未検証。

## M4のOllamaで和訳・注釈・確認テストの草案を作る

`tools/prepare_collector_lessons.py` は、受信済みの記事パックを入力に、M4のOllamaへループバック接続する。既定のモデルは `gemma3:4b`。以下は記事内のレッスンを文書IDとレッスンIDで指定する例。複数の `--lesson` を渡せる。同じ出力先で再開すると、検証済みの和訳と設問を工程ごとに再利用する。

```sh
collector="$HOME/Library/Application Support/EigonouCollector"
python3 -B tools/prepare_collector_lessons.py \
  --pack "$collector/article-inbox/<ZIPのSHA-256>" \
  --output "$collector/ollama-pilot/<実行名>" \
  --lesson 318:1 --lesson 321:1
```

出力先の `progress.json` で進捗を、各レッスンの `draft.json` でレビュー用の草案を確認できる。文IDの一致、日本語の有無、注釈の英語が本文にあること、選択肢の重複、正解番号、根拠IDの範囲を検証する。英文は受信したまま保持する。和訳の忠実さや正解の一意性、原文の固定リビジョンとの照合は教材レビューで扱う。

一括分割の結果を使うには `--plan` と `--next` を指定する。確認印が付いた候補は分割結果の `review_list` に残る。草案を作った候補と生成検査で保留になった候補は、同じ出力先での次回の一括実行から外れる。草案の採用とアプリへの登録は別工程。分割案を変更した場合は新しい出力先を指定する。

```sh
python3 -B tools/prepare_collector_lessons.py \
  --pack "$article_pack" --plan .build/stage3/lesson-plan.json \
  --output .build/stage4-planned --next 5
```

語彙注釈の英日が逆の場合は、入れ替えた英語が本文の語句と一致した時だけ補正する。設問は正解と誤答を別々に生成し、正解の位置はプログラムが割り当てる。設問が保留になった場合は `--reuse-translations` を使い、同じ記事パック・モデル・語彙マスターで作った和訳を再利用できる。

### クイズなしの読み物を生成する

`--reading-only` を指定すると、和訳と語彙注釈を保存した時点で草案が完成し、`question` は `null` になる。従来モードと出力先を分ける。記事パック・分割案・モデル・語彙マスターが一致する場合は、`--reuse-translations` で従来モードの和訳を再利用できる。

保存済みのDeepL和訳を使う場合は、`--reading-only --deepl-translations <JSON>` を指定する。JSONの `lessons` は `文書ID:レッスンID` をキーとし、各レッスンに `source`、`section`、`units`（各文の `id`、`english`、`deepl`）を持つ。出典・節名・文ID・英文を照合した後、和訳をそのまま草案に保存し、Ollamaで語彙注釈を生成する。処理はローカルで完結する。採用前に訳と注釈の意味を確認する。

「不明」だけの語彙注釈は除外し、検査記録に残す。保存済みの10本・41文を再処理し、追加のAPI呼び出しなしで3件を除外した。内容を再確認した結果、アプリ登録前の候補は4本から5本になった。訳や注釈の意味のずれは、この検査では判定できない。

iOSの辞書を使う読み物は `--reading-only --deepl-translations <JSON> --dictionary-only` で作れる。和訳を照合して保存し、新しい語彙注釈の生成を省略する。M1から引き継いだ注釈がある場合は保持する。

`tools/translate_collector_readings.py` に加工パック、原文スナップショット、分割案と対象IDの一覧（`--selection` のJSONに `lessons` 配列）を渡すと、照合済みの英文と見出しをDeepLで和訳する。APIキーはmacOSのキーチェーンの `Eigonou DeepL API` から読む。レッスンごとに `--output` に保存し、再開時は保存済みの訳を再送しない。`--dry-run` では入力の照合までを行う。

まとめて翻訳する場合は `--batch-lessons 8 --check-budget` を使う。同じ記事内のレッスンをまとめて送り、事前にDeepLの残り文字数を確認する。短時間の呼び出し制限が返ったときは間隔を空けて再試行する。

他の翻訳APIを使う場合は `--provider google` または `--provider azure` を指定する。DeepLの制限時だけ切り替える場合は `--provider deepl --fallback google` のように指定する。Google Cloud Translation Basicのキーはキーチェーンの `Eigonou Google Translation API`、Azure Translatorのキーは `Eigonou Azure Translator API` から読む。AzureでGlobal以外のリージョンを選んだ場合は `--azure-region` も指定する。翻訳元のAPIはレッスンごとに記録し、再開時は保存済みの訳をそのまま使う。和訳入力は `--translations` で指定できる。旧オプションの `--deepl-translations` も利用できる。

`tools/register_collector_readings.py` に受信済みの加工パック（`--pack`）、原文スナップショットのルート（`--raw`）、分割案、保存済みの和訳、草案フォルダを渡す。`--selection` のJSONにシリーズの表示情報と、`文書ID:先頭文ID` ごとのシリーズ、題名、暫定の構文Level、必要なら保留理由を指定する。原文の版・ハッシュ、本文の順序、チャンク、保存済みの訳、出典・ライセンスを照合し、保留以外を `--output` の同梱JSONに登録する。`--report` に登録・保留の結果を保存する。同じ入力を再実行しても追加は重複しない。形式検査では和訳の意味までは判定できない。

アプリへの初回登録では、M4で `spaCy` と `en_core_web_sm` を使い、`content/masters/chunk_rules.json` のルールで新規英文を再分割する。全チャンクを連結して英文と一致することを検査してから、同梱JSONを書き込む。M4の検証では `.build/chunk-pilot/venv/bin/python` を使用した。この処理にはOllamaを使わない。再登録時は既存のチャンクを保持し、英文や和訳などの不一致は拒否する。報告JSONの `chunks` に分割した文数、ルールの版、時間、7語以上のチャンク数の前後を記録する。

重要語や固有名詞の訳を固定する試験では `--translation-glossary <JSON>` を指定する。JSONの `article_digest` に入力の `articles_sha256` を、`terms` に文書IDごとの「英文中の語句 → 指定訳」を入れる。対象語句がある文の訳に指定訳が含まれなければ、その出力を保留する。用語集が異なる実行は別の出力先を使う。この検査では周囲の訳の意味までは確認できない。

`--translation-batch-size 1` で、前後の文を参考情報として渡しながら、1文ずつ翻訳できる。既定は一度に最大6文。文数が異なる試験結果は別の出力先に保存する。

### 一括分割から作った草案の品質検査（試験）

`tools/review_collector_drafts.py` に草案フォルダと同じ分割案を指定する。本文と出典の一致、和訳の有無、設問の形式と参照先をプログラムで検査する。Ollamaは生成時の正解番号を受け取らず、選択肢ごとに本文の根拠を調べる。和訳は別の問い合わせで点検する。

```sh
python3 -B tools/review_collector_drafts.py \
  --drafts .build/stage4-planned --plan .build/stage3/lesson-plan.json \
  --output .build/stage5-review
```

結果は `review.json` に記録する。意味検査で印が付かなかった場合も試験中はレビュー待ちとする。設問解説の妥当性、語彙注釈の意味、英文の事実関係や学習上の適性はこの試験の判定対象外。

2026-12-07の4草案では形式検査は全件通過。意図的に英文、根拠ID、正解番号を変えた試験では拒否した。Ollamaの検査は約121秒。2件は設問レビューの出力検査で保留し、残り2件はいずれも設問・訳に確認印が付いた。設問と正解が噛み合わない案を止めた一方、原文にあるカードの指定を「原文にない」と指摘する誤判定も確認した。自動採用の基準と採用率は未検証。

`tools/triage_collector_drafts.py --drafts <草案出力先> --review <review.json> --output <判定結果JSON>` は、直近の生成バッチを通過候補・保留・形式不合格に振り分け、理由と通過候補の英語語数を記録する。生成や意味検査を再実行せず、検査が済んでいない草案や要確認の印が付いた草案は保留する。試験の5候補は全件保留で、通過候補は0本だった。

### M1で解説を付けて残した難語の試験形式

M1で残すと判断した語句は、その文の `first_use_notes_en` に本文中の語句と短い英語解説の対応を入れる。例は `"first_use_notes_en": {"plateau": "a large, flat area of high land"}`。これまでの日本語注釈 `first_use_notes` も引き継ぐ。注釈は本文やチャンクと別のデータとして保存する。

M1は点検を済ませた本文の各文に `first_use_notes_en` を入れる。解説が要らなければ空の `{}` を入れ、点検記録がない文では項目を省く。M4の `draft.json` と `progress.json` には `m1_english_note_review` として全件・一部・記録なしの状態と点検済み文数を出す。この件数はM1の作業記録に基づく。解説の内容が正しいかは別途確認する。

M4では対象語句がその文に実際に出てくることを確認する。確認できた注釈は草案にそのまま残し、同じレッスンで対象語句の注釈を作り直さない。欠けた注釈や本文と一致しない語句は要確認とする。アプリでの英語注釈の表示は別途検証する。

続きの処理では `--lesson` の代わりに `--next 10` を指定すると、未処理の10本を選ぶ。以前の出力先も除外するには `--skip-processed-from <出力先>` を追加する。指定は複数可。保留分だけを再試行する場合は、文書IDとレッスンIDを `--lesson` で指定する。

## 生成数
教材生成数は未確定。旧目標案（単文1万、物語300、理解問題1500）は参考値。まず各Level10文・計150文を試作して勾配とチャンク分割を検証する。生成費・品質検証工数は未測定。
## 著作権・ライセンス
NGSL、Wikipedia、Wikivoyageは実データ取得時にバージョンと利用・再配布条件を確認し、content/masters/LICENSE.md 等に記録。Wikipedia/Wikivoyageは商用利用可能だが、原文の転載・翻案に当たる場合はCC BY-SA等の出典表示・ライセンス条件に対応する。事実情報を参照した独自英文と、転載・翻案を区別して管理し、教材から素材を追跡可能にする。著作権切れ文学も出典を記録。
出典表示（決定）：Wikipedia・Wikivoyage等の素材を使った教材は、アプリ内に出典（記事名・URL・ライセンス名等）を表示してよい。転載・翻案の場合は、適用ライセンスが求める出典表示等の条件を満たす。表示場所（解説画面、Stage 4結果画面、設定内のクレジット一覧等）と表示形式は未定。APIキーをアプリやリポジトリに含めない。
## 生成指示例
基本語彙（NGSL＋許可済み例外語彙）のみ、指定Levelの構文・テーマ・動詞の用法を自然に使う。Chunk Ruleに従い意味単位で分割し、連結すると原文になるようにする。日本語訳と短い解説、実際に使われたタグ・用法を付与。素材を使う場合は事実を参照し原文をそのまま写さない。JSON以外を返さない。物語問題は指定パターンで、本文に根拠があり、正解が一つになるようにする。
