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

語彙注釈の英日が逆の場合は、入れ替えた英語が本文の語句と一致した時だけ補正する。設問は正解と誤答を別々に生成し、正解の位置はプログラムが割り当てる。設問が保留になった場合は `--reuse-translations` を使い、同じ記事パック・モデル・語彙マスターで作った和訳を再利用できる。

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
