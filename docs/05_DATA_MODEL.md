# データモデル（実装案）
## アプリ同梱教材（content/output）
LessonSeriesは `lesson-series.json` で管理する。`id`、`title`、`summary`、`genreID`、`cover`、`lessonIDs` を持ち、`lessonIDs` の配列順でシリーズ内のレッスンを表示する。個々のレッスンのIDは、学習履歴やお気に入りでも使う。

Sentence: id, text, translation, chunks:[String], level:Int(1〜15暫定), genres:[String], verbs:[String], prepositions:[String], usages:[String]（Usage ID、任意）, grammar:[String], explanation:String, acceptedAnswers:[String]（Writing許容解、任意）, sourceID:String（任意、素材由来の場合。アプリ内の出典表示に使う）, standalone:Bool。
wordsはtextから生成する案。活用形・複数形は基本形タグに正規化。to不定詞を前置詞と誤分類しない。助動詞・句動詞の扱いは要定義。level・grammarは独立に付与し、grammarからlevelを機械的に決めない。genres/verbs/prepositionsの値はCategory MasterのIDを参照。
Story: id, title, sentenceIDs:[String]（順序保持）, level, genres, kind（narrative/expository等、案）, sourceIDs:[String]（任意）, questions:[Question]。物語専用英文もSentenceとして保存し、standalone:falseで単文出題への混入を防ぐ。
Question: id, pattern（Question Pattern MasterのID）, question, choices:[String], correctAnswer:Int（0始まり）, explanation, evidenceSentenceIDs:[String]（根拠文、案）。
Progress: contentID, mode, stage, level, attempts, correctCount, lastStudiedAt（ISO8601）。Readingの○は自己申告なので客観的正答とは別の指標にする案。Writing/物語問題は客観判定。進捗のキーとレベル管理単位は要決定。

レッスンの学習履歴は、教材データと別に端末のApplication Supportへ保存する。完了時に教材ID、モード、日時、教材の文数・チャンク数・構文難易度の最大値を記録する。確認テスト付きの教材では正答数と設問数も保存する。Readingの場合は完了した文で使用した読み方、到達したチャンク位置の最大値、自動表示を使った場合の表示時間の算出条件も記録する。体感難易度と理由の回答は同じ履歴に追記する。正答率は確認テストを受けた記録を対象に、正答数を設問数で割って求める。
Source（同梱用の出典情報、案）: id, title, url, license, retrievedAt。素材の原文は同梱しない。
## 開発用マスター（content/masters、アプリ同梱は必須ではない）
levels, vocabulary(NGSL), vocabulary_extra, categories, verb_usages, preposition_usages, question_patterns, chunk_rules, 素材マスター（sources）。各項目はdocs/09。
## 検証
JSONルートは配列（試作）。スキーマバージョン・教材バージョンはmanifestで管理する案。ID重複禁止、参照整合性（カテゴリ・用法・素材・パターンID含む）、チャンクを順に連結し空白等を正規化した結果がtextと完全一致すること、許容解を採用する場合は、acceptedAnswersが同じ単語を同じ出現回数で含むこと（正規化ルールは未確定）。サンプルは少量の動作確認用で教育監修済みではなく、旧7段階Level・旧チャンク分割のまま（v2未対応）。
