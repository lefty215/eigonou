# アーキテクチャ
## アプリ
教材JSON（content/output）→ ContentRepository → ReadingEngine / WritingEngine → UI。ProgressRepositoryは別にローカル保存。アプリバンドルの教材は読み取り専用。教材生成ツール・マスター・素材はアプリ外。
推奨構成：Domain（Sentence/Story/Question/Progress）、Data（JSON decoder, repositories）、Learning（状態遷移・判定・タイマー）、Features（Reading/Writing/Settings）、DesignSystem、Resources、Tests。
SwiftUI/Codableを候補とする。初期はJSON読み込みとメモリ内タグ索引。件数増加時はファイル分割、必要ならSQLiteをRepositoryの内部に導入。画面からJSONを直接操作しない。Androidでも同じスキーマ・IDを利用。
カテゴリ一覧（Genre/Verb/Preposition）はハードコードせず、同梱するカテゴリ定義（categories.jsonから出力）を読む。
進捗はApplication Support等の書き込み領域に原子的保存する案。設定はUserDefaults候補。教材バージョンと安定IDで更新時も進捗を維持。保存失敗・破損・空検索・タイマーのライフサイクルを扱う。
Repository API案：fetch(level, genre, verb, preposition), fetchStory, fetchRandom, loadProgress, saveProgress。空条件は全件。抽出後の出題順・重複回避は要決定。
独自バックエンド・アカウント・同期なし。学習はオフライン、実行時にAI APIや教材生成サーバーを使わない。広告・課金は外部通信があり得る。Firebase Hostingは公式サイトのみ、専用プロジェクト推奨。rigorous.web.app または eigonou.web.app は候補で取得未確認。
## 教材管理領域（ディレクトリ構成案）
```
content/
  masters/   levels.json, ngsl_original.csv, vocabulary.json, vocabulary_extra.json,
             categories.json, verb_usages.json, preposition_usages.json,
             question_patterns.json, chunk_rules.json, LICENSE.md
  sources/   wikipedia/, wikivoyage/, literature/
  generator/ validator/ reviewer/
  output/    sentences.json, stories.json   ← アプリに同梱する完成教材
```
教材生成用マスターと同梱教材を分離。JSON・CSVをGitで管理。現段階で教材管理にSQLやFirebaseは導入しない。既存の samples/ と tools/ は content/ 導入時に移行または整理する（未定）。
