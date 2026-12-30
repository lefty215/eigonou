import Foundation

struct Sentence: Decodable, Identifiable, Equatable {
    let id: String
    let text: String
    let translation: String
    let chunks: [String]
    let level: Int
    let genres: [String]
    let verbs: [String]
    let prepositions: [String]
    let usages: [String]?
    let grammar: [String]
    let explanation: String
    let acceptedAnswers: [String]?
    let sourceID: String?
    let standalone: Bool
    let vocabulary: [VocabularyNote]?

    func includes(_ category: Category) -> Bool {
        switch category.axis {
        case .genre: genres.contains(category.id)
        case .verb: verbs.contains(category.id)
        case .preposition: prepositions.contains(category.id)
        }
    }
}

struct VocabularyNote: Decodable, Equatable, Identifiable {
    let term: String
    let meaning: String

    var id: String { term }
}

struct Story: Decodable, Identifiable {
    let id: String
    let title: String
    let sentenceIDs: [String]
    let level: Int
    let genres: [String]
    let kind: String?
    let sourceIDs: [String]?
    let questions: [Question]
}

struct Lesson: Decodable, Identifiable {
    let id: String
    let title: String
    let sentenceIDs: [String]
    let questions: [Question]
    let sourceID: String?
}

struct LessonSeries: Decodable, Identifiable {
    let id: String
    let title: String
    let summary: String
    let genreID: String
    let cover: String
    let lessonIDs: [String]
    let latestLessonAddedAt: Date?

    /// 出さないレッスンを除いたシリーズ。1本も残らなければ nil。
    func removing(_ hidden: Set<String>) -> LessonSeries? {
        let visible = lessonIDs.filter { !hidden.contains($0) }
        guard !visible.isEmpty else { return nil }
        return LessonSeries(id: id, title: title, summary: summary, genreID: genreID, cover: cover,
                            lessonIDs: visible, latestLessonAddedAt: latestLessonAddedAt)
    }
}

enum SeriesSortOrder: String, CaseIterable {
    case easiest = "やさしい順"
    case newest = "新着順"
    case oldest = "古い順"
    case mostLessons = "レッスンが多い順"
    case fewestLessons = "レッスンが少ない順"

    func sorted(_ series: [LessonSeries], in repository: ContentRepository) -> [LessonSeries] {
        switch self {
        case .easiest:
            series.sorted { repository.averageWords(of: $0) < repository.averageWords(of: $1) }
        case .newest:
            series.sorted { ($0.latestLessonAddedAt ?? .distantPast) > ($1.latestLessonAddedAt ?? .distantPast) }
        case .oldest:
            series.sorted { ($0.latestLessonAddedAt ?? .distantFuture) < ($1.latestLessonAddedAt ?? .distantFuture) }
        case .mostLessons:
            series.sorted { $0.lessonIDs.count > $1.lessonIDs.count }
        case .fewestLessons:
            series.sorted { $0.lessonIDs.count < $1.lessonIDs.count }
        }
    }
}

struct LessonSource: Decodable {
    struct Reference: Decodable, Identifiable {
        let title: String
        let url: URL

        var id: URL { url }
    }

    let id: String
    /// true の出典から作ったレッスンは、教材に残したまま利用者に出さない。
    let hidden: Bool?
    let title: String
    let publisher: String?
    let section: String
    let url: URL
    let license: String?
    let licenseURL: URL?
    let references: [Reference]?

    var creditTitle: String {
        "出典：\(publisher ?? "Wikivoyage")「\(title)」"
    }
}

private struct SourcedLessons: Decodable {
    let sources: [LessonSource]
    let lessons: [Lesson]
    let sentences: [Sentence]
}

struct Question: Decodable, Identifiable {
    let id: String
    let pattern: String?
    let question: String
    let choices: [String]
    let correctAnswer: Int
    let explanation: String
    let evidenceSentenceIDs: [String]?
}

enum Axis: String, Codable, CaseIterable {
    case genre, verb, preposition

    var label: String {
        switch self {
        case .genre: "ジャンル"
        case .verb: "動詞"
        case .preposition: "前置詞"
        }
    }
}

struct Category: Decodable, Identifiable, Equatable {
    let id: String
    let axis: Axis
    let label: String
    let icon: String?
    let japaneseLabel: String?
    let colorHex: String?
}

struct ContentRepository {
    private struct VocabularyMaster: Decodable {
        let lemmas: [String]
        let supplementaryLemmas: [String]
    }

    let basicVocabulary: Set<String>
    let sentences: [Sentence]
    let stories: [Story]
    let categories: [Category]
    let lessons: [Lesson]
    let series: [LessonSeries]
    /// 全シリーズから選んだレッスンをテーマごとにまとめた棚。レッスン自体は元のシリーズにも残る。
    let featured: [LessonSeries]
    private let averageWords: [String: Double]
    private let lessonsByID: [String: Lesson]
    private let lessonSentences: [String: Sentence]
    private let lessonSources: [String: LessonSource]

    enum Error: Swift.Error {
        case missingResource(String)
        case invalidContent
    }

    init(bundle: Bundle = .main) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        func load<T: Decodable>(_ name: String) throws -> T {
            guard let url = bundle.url(forResource: name, withExtension: "json") else {
                throw Error.missingResource(name)
            }
            return try decoder.decode(T.self, from: Data(contentsOf: url))
        }

        let sentences: [Sentence] = try load("sentences")
        let stories: [Story] = try load("stories")
        let categories: [Category] = try load("categories")
        let vocabulary: VocabularyMaster = try load("vocabulary")
        let baseLessons: [Lesson] = try load("lessons")
        let series: [LessonSeries] = try load("lesson-series")
        let featured: [LessonSeries] = try load("featured-lessons")
        let baseLessonSentences: [Sentence] = try load("lesson-sentences")
        let guides: SourcedLessons = try load("wikivoyage-lessons")
        let business: SourcedLessons = try load("business-lessons")
        let collector: SourcedLessons = try load("collector-lessons")
        let sourcedLessons = [guides, business, collector]
        let lessons = baseLessons + sourcedLessons.flatMap(\.lessons)
        let lessonSentences = baseLessonSentences + sourcedLessons.flatMap(\.sentences)
        let sources = sourcedLessons.flatMap(\.sources)
        let sentenceIDs = Set(sentences.map(\.id))
        let lessonSentenceIDs = Set(lessonSentences.map(\.id))
        let sourceIDs = Set(sources.map(\.id))
        let questions = stories.flatMap(\.questions) + lessons.flatMap(\.questions)
        let categoryKeys = categories.map { "\($0.axis.rawValue):\($0.id)" }
        let lessonIDs = Set(lessons.map(\.id))
        let genreIDs = Set(categories.filter { $0.axis == .genre }.map(\.id))
        guard sentences.contains(where: \.standalone),
              sentenceIDs.count == sentences.count,
              lessonSentenceIDs.count == lessonSentences.count,
              sourceIDs.count == sources.count,
              sentenceIDs.isDisjoint(with: lessonSentenceIDs),
              lessonIDs.count == lessons.count,
              Set((series + featured).map(\.id)).count == series.count + featured.count,
              (series + featured).allSatisfy({ series in
                  let references = Set(series.lessonIDs)
                  return !references.isEmpty && references.count == series.lessonIDs.count &&
                      references.isSubset(of: lessonIDs) && genreIDs.contains(series.genreID)
              }),
              Set(sentences.map { Self.normalizedSpacing($0.text) }).count == sentences.count,
              Set(stories.map(\.id)).count == stories.count,
              Set(questions.map(\.id)).count == questions.count,
              Set(categoryKeys).count == categories.count,
              (sentences + lessonSentences).allSatisfy({
                  (1...15).contains($0.level) && !$0.chunks.isEmpty &&
                  ($0.sourceID.map(sourceIDs.contains) ?? true) &&
                  $0.chunks.allSatisfy { !Self.normalizedSpacing($0).isEmpty } &&
                  Self.normalizedSpacing($0.chunks.joined(separator: " ")) == Self.normalizedSpacing($0.text)
              }),
              questions.allSatisfy({
                  $0.choices.count >= 2 && Set($0.choices).count == $0.choices.count &&
                  $0.choices.indices.contains($0.correctAnswer)
              }),
              lessons.allSatisfy({ lesson in
                  !lesson.sentenceIDs.isEmpty &&
                  (lesson.sourceID.map(sourceIDs.contains) ?? true) &&
                  Set(lesson.sentenceIDs).isSubset(of: lessonSentenceIDs) &&
                  lesson.questions.allSatisfy {
                      Set($0.evidenceSentenceIDs ?? []).isSubset(of: Set(lesson.sentenceIDs))
                  }
              }),
              stories.allSatisfy({ story in
                  (1...15).contains(story.level) && !story.sentenceIDs.isEmpty &&
                  Set(story.sentenceIDs).isSubset(of: sentenceIDs) && !story.questions.isEmpty &&
                  story.questions.allSatisfy {
                      Set($0.evidenceSentenceIDs ?? []).isSubset(of: Set(story.sentenceIDs))
                  }
              }) else {
            throw Error.invalidContent
        }
        let hiddenSourceIDs = Set(sources.filter { $0.hidden == true }.map(\.id))
        let hiddenLessonIDs = Set(lessons.filter { $0.sourceID.map(hiddenSourceIDs.contains) == true }.map(\.id))
        let visibleLessons = lessons.filter { !hiddenLessonIDs.contains($0.id) }
        let visibleSeries = series.compactMap { $0.removing(hiddenLessonIDs) }
        let visibleFeatured = featured.compactMap { $0.removing(hiddenLessonIDs) }
        self.sentences = sentences
        self.stories = stories
        self.categories = categories
        self.basicVocabulary = Set((vocabulary.lemmas + vocabulary.supplementaryLemmas).map { $0.lowercased() })
        self.lessons = visibleLessons
        self.series = visibleSeries
        self.featured = visibleFeatured
        let lessonsByID = Dictionary(uniqueKeysWithValues: visibleLessons.map { ($0.id, $0) })
        self.lessonsByID = lessonsByID
        self.lessonSentences = Dictionary(uniqueKeysWithValues: lessonSentences.map { ($0.id, $0) })
        let wordCounts = Dictionary(uniqueKeysWithValues: lessonSentences.map { ($0.id, LevelProgress.wordCount($0.text)) })
        self.averageWords = Dictionary(uniqueKeysWithValues: (visibleSeries + visibleFeatured).map { series in
            let counts = series.lessonIDs.flatMap { lessonsByID[$0]?.sentenceIDs ?? [] }.compactMap { wordCounts[$0] }
            return (series.id, Double(counts.reduce(0, +)) / Double(counts.count))
        })
        self.lessonSources = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
    }

    /// 1文の平均の単語数。
    func averageWords(of series: LessonSeries) -> Double { averageWords[series.id] ?? 0 }

    func sentences(in lesson: Lesson) -> [Sentence] {
        lesson.sentenceIDs.compactMap { lessonSentences[$0] }
    }

    func lesson(id: String) -> Lesson? { lessonsByID[id] }

    /// 通常のシリーズと、おすすめの棚の両方から探す。
    func series(id: String?) -> LessonSeries? {
        series.first { $0.id == id } ?? featured.first { $0.id == id }
    }

    func lessons(in series: LessonSeries) -> [Lesson] {
        series.lessonIDs.compactMap { lessonsByID[$0] }
    }

    func source(for lesson: Lesson) -> LessonSource? {
        lesson.sourceID.flatMap { lessonSources[$0] }
    }

    func lessons(matching category: Category) -> [Lesson] {
        return lessons.filter { lesson in
            lesson.sentenceIDs.contains { lessonSentences[$0]?.includes(category) == true }
        }
    }

    func standaloneSentences(for category: Category?) -> [Sentence] {
        sentences
            .filter { $0.standalone && (category.map($0.includes) ?? true) }
            .sorted { ($0.level, $0.id) < ($1.level, $1.id) }
    }

    private static func normalizedSpacing(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

enum SubjectKind: String, Codable, CaseIterable {
    case inanimate, it, there, gerund
}

struct SubjectQuestion: Decodable, Identifiable {
    let id: String
    let kind: SubjectKind
    let prompt: String
    let cue: String
    let choices: [String]
    let correctAnswer: Int
    let sentence: String
    let explanation: String
}

struct SubjectPerspectiveQuestion: Decodable, Identifiable {
    struct Option: Decodable, Identifiable {
        let subject: String
        let sentence: String?

        var id: String { subject }
    }

    let id: String
    let prompt: String
    let options: [Option]

    var examples: [Option] { options.filter { $0.sentence != nil } }
    var correctOptionIDs: Set<String> { Set(examples.map(\.id)) }
}

extension ContentRepository {
    static func loadSubjectQuestions(bundle: Bundle = .main) throws -> [SubjectQuestion] {
        guard let url = bundle.url(forResource: "subject-questions", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let questions = try JSONDecoder().decode([SubjectQuestion].self, from: Data(contentsOf: url))
        guard !questions.isEmpty, Set(questions.map(\.id)).count == questions.count,
              questions.allSatisfy({ question in
                  question.choices.count == 4 && Set(question.choices).count == 4
                      && question.choices.indices.contains(question.correctAnswer)
                      && question.sentence.hasPrefix(question.choices[question.correctAnswer] + " ")
              }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return questions
    }

    static func loadSubjectPerspectiveQuestions(bundle: Bundle = .main) throws -> [SubjectPerspectiveQuestion] {
        guard let url = bundle.url(forResource: "subject-perspectives", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let questions = try JSONDecoder().decode([SubjectPerspectiveQuestion].self, from: Data(contentsOf: url))
        guard !questions.isEmpty, Set(questions.map(\.id)).count == questions.count,
              questions.allSatisfy({ question in
                  let options = question.options
                  let examples = question.examples
                  return !question.prompt.isEmpty && Set(options.map(\.id)).count == options.count
                      && options.allSatisfy { !$0.subject.isEmpty }
                      && examples.count >= 2 && examples.count < options.count
                      && examples.allSatisfy { $0.sentence?.hasPrefix($0.subject + " ") == true }
              }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return questions
    }
}

struct StarterLesson: Decodable, Identifiable {
    enum Kind: String, Decodable, CaseIterable {
        case focused, mixed, story

        var title: String {
            switch self {
            case .focused: "型ごとの練習"
            case .mixed: "混合練習"
            case .story: "短いストーリー"
            }
        }
    }

    struct Line: Decodable, Identifiable {
        let id: String
        let english: String
        let chunks: [String]
    }

    struct Check: Decodable {
        let question: String
        let choices: [String]
        let answer: Int
    }

    let id: String
    let kind: Kind
    let title: String
    let sentences: [Line]
    let check: Check?

    var practiceSentences: [Line] {
        kind == .mixed ? sentences.shuffled() : sentences
    }
}

extension ContentRepository {
    static func loadStarterCourse(bundle: Bundle = .main) -> Result<[StarterLesson], Swift.Error> {
        Result {
            guard let url = bundle.url(forResource: "starter-course", withExtension: "json") else {
                throw Error.missingResource("starter-course")
            }
            let lessons = try JSONDecoder().decode([StarterLesson].self, from: Data(contentsOf: url))
            let sentences = lessons.flatMap(\.sentences)
            guard !lessons.isEmpty, Set(lessons.map(\.id)).count == lessons.count,
                  Set(sentences.map(\.id)).count == sentences.count,
                  lessons.allSatisfy({ lesson in
                      !lesson.sentences.isEmpty && !lesson.title.isEmpty &&
                      (lesson.check.map { !$0.question.isEmpty && $0.choices.indices.contains($0.answer) } ?? true)
                  }),
                  sentences.allSatisfy({ line in
                      !line.chunks.isEmpty &&
                      line.chunks.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } &&
                      line.chunks.joined() == line.english
                  }) else {
                throw Error.invalidContent
            }
            return lessons
        }
    }
}

/// 練習の始めの説明や、間違えたときのヒントに使う言葉。本編のステージと、スピンアウトの段で共用する。
struct StarterTopic: Decodable {
    let title: String
    /// 名前の前に銅の冠を付ける。
    let crowned: Bool
    let instruction: String
    let example: String
    let exampleMeaning: String
    let hint: String
    let writingInstruction: String
}

struct StarterSprint: Identifiable {
    enum Stage: Int, Decodable, CaseIterable, Hashable {
        case svo = 1
        case addedInformation = 2
        case thoughts = 3
        case reasons = 4
        case describing = 5
        case purpose = 6
        case longSubject = 7
        case combined = 8

        var title: String {
            switch self {
            case .svo: "ステージ1　誰が何をする"
            case .addedInformation: "ステージ2　場所・時間"
            case .thoughts: "ステージ3　思っていること"
            case .reasons: "ステージ4　理由をつなぐ"
            case .describing: "ステージ5　後ろから説明する"
            case .purpose: "ステージ6　目的を足す"
            case .longSubject: "ステージ7　長い主語をつかむ"
            case .combined: "ステージ8　全部を合わせる"
            }
        }

        /// 1文を区切る数。ステージ7からは、少しずつ長くなるので幅がある。
        var chunkCounts: ClosedRange<Int> {
            switch self {
            case .svo: 3...3
            case .addedInformation, .thoughts, .reasons, .describing, .purpose: 4...4
            case .longSubject: 3...7
            case .combined: 4...9
            }
        }
    }

    struct Question: Decodable, Identifiable {
        let id: String
        let chunks: [String]
        let meaning: String
        let check: StarterLesson.Check
    }

    static let questionCount = 10
    static let passingScore = 9

    let id: String
    /// 本編のステージ。スピンアウトは nil。
    let stage: Stage?
    let topic: StarterTopic
    let title: String
    let questions: [Question]
}

extension StarterSprint: Decodable {
    private enum CodingKeys: String, CodingKey { case id, stage, title, questions }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let stage = try values.decode(Stage.self, forKey: .stage)
        self.init(id: try values.decode(String.self, forKey: .id), stage: stage, topic: stage.topic,
                  title: try values.decode(String.self, forKey: .title),
                  questions: try values.decode([Question].self, forKey: .questions))
    }
}

extension StarterSprint.Stage {
    var topic: StarterTopic {
        func topic(_ instruction: String, _ example: String, _ meaning: String, hint: String, writing: String) -> StarterTopic {
            StarterTopic(title: title, crowned: rawValue >= Self.longSubject.rawValue, instruction: instruction,
                         example: example, exampleMeaning: meaning, hint: hint, writingInstruction: writing)
        }
        return switch self {
        case .svo:
            topic("「誰が → 何をする → 何を・誰に」の順に意味を受け取ります。",
                  "I / read / the book.", "私が → 読む → その本を",
                  hint: "最初のチャンクが誰を表しているかを押さえて、動作と対象を続けてみましょう。",
                  writing: "日本語を見て「誰が → 何をする → 何を・誰に」の順に単語を並べます。")
        case .addedInformation:
            topic("誰が何をしたかを頭に残して、最後の「どこで」か「いつ」を足します。",
                  "I / found / my keys / under the bed.", "鍵を見つけた → ベッドの下で",
                  hint: "誰が何をしたかを頭に残し、最後のチャンクが場所と時間のどちらを表すか考えてみましょう。",
                  writing: "日本語を見て「誰が何をする」を組み立て、場所か時間を文末に一つ足します。")
        case .thoughts:
            topic("考えている人をつかみ、その人が思っている内容を後ろから受け取ります。",
                  "I think / the boy / likes / the book.", "私が思う → 男の子がその本を気に入っている",
                  hint: "思っている人と、その内容の中で動作をする人を順に押さえてみましょう。",
                  writing: "「誰が思っているか」を最初に置き、思っている内容を「誰が何をする」の形で続けます。")
        case .reasons:
            topic("何をしたかをつかみ、becauseの後ろで理由を受け取ります。",
                  "I / took / the bus / because it was raining.", "バスに乗った → 雨が降っていたから",
                  hint: "becauseの前で行動をつかみ、後ろでその理由を確かめましょう。",
                  writing: "日本語を見て先に行動を組み立て、becauseの後ろに理由を続けます。")
        case .describing:
            topic("人や物をつかみ、後ろの説明でどの人・どの物かをしぼります。",
                  "I / know / the man / who lives next door.", "男性を知っている → 隣に住んでいる人",
                  hint: "後ろの説明が、どの人・どの物についてのものか確かめましょう。",
                  writing: "日本語を見て、人や物を先に置き、その説明をすぐ後ろに続けます。")
        case .purpose:
            topic("何をしたかをつかみ、toの後ろで目的やしてほしいことを受け取ります。",
                  "I / went / to the shop / to buy milk.", "店に行った → 牛乳を買うために",
                  hint: "toの後ろの動作が何のためか、誰がする動作かを確かめましょう。",
                  writing: "日本語を見て先に行動や相手を組み立て、最後にtoで目的やしてほしいことを足します。")
        case .longSubject:
            topic("人や物の説明が終わるまで主語をためて、そのあとの「どうした」につなぎます。",
                  "The girl / by the window / was sick.", "窓のそばの女の子が → 具合が悪かった",
                  hint: "どこまでが主語で、どれがその主語の動作や様子かを確かめましょう。",
                  writing: "日本語を見て、人や物とその説明を先に全部置き、そのあとに「どうした」を続けます。")
        case .combined:
            topic("ここまでの形が1つの文にまとまって出ます。前から1つずつ足していきます。",
                  "She / went / to the shop / to buy milk / because her mother was sick.", "店へ行った → 牛乳を買うために → お母さんの具合が悪かったから",
                  hint: "誰の話かをつかみ直しながら、場所、目的、理由を1つずつ足してみましょう。",
                  writing: "日本語を見て「誰が・どうした」を先に置き、場所、目的、理由を後ろに足していきます。")
        }
    }
}

/// 本編のステージ6から枝分かれする、横に広げるシリーズ。教材の `starter-spinouts.json` に足すと、画面にも増える。
struct StarterSpinout: Decodable, Identifiable {
    struct Step: Decodable {
        private struct WritingItem: Decodable {
            let id: String
            let chunks: [String]
            let meaning: String
            let acceptedAnswers: [String]?
        }

        private enum CodingKeys: String, CodingKey { case reading, writing }

        let topic: StarterTopic
        let reading: [StarterSprint]
        let writing: [StarterWritingSprint]

        init(from decoder: Decoder) throws {
            let topic = try StarterTopic(from: decoder)
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let questions = try values.decode([StarterSprint.Question].self, forKey: .reading)
            let items = try values.decode([WritingItem].self, forKey: .writing)
            self.topic = topic
            reading = questions.inSprints.enumerated().map { index, group in
                StarterSprint(id: "sprint-" + group[0].id, stage: nil, topic: topic,
                              title: "スプリント\(index + 1)", questions: group)
            }
            writing = StarterWritingSprint.make(items.map {
                StarterWritingQuestion(id: $0.id, chunks: $0.chunks, meaning: $0.meaning, stage: nil, topic: topic,
                                       acceptedAnswers: $0.acceptedAnswers, showsJapanese: true)
            })
        }
    }

    let id: String
    let title: String
    let description: String
    let steps: [Step]

    static let chunkCounts = 2...14

    var readingSprints: [StarterSprint] { steps.flatMap(\.reading) }
    var writingSprints: [StarterWritingSprint] { steps.flatMap(\.writing) }
}

/// ステージに入らない「書く」のスプリント（スピンアウトと、日本語なし）。
struct StarterWritingSprint: Identifiable {
    let id: String
    let number: Int
    let questions: [StarterWritingQuestion]

    static func make(_ questions: [StarterWritingQuestion]) -> [Self] {
        questions.inSprints.enumerated().map { Self(id: "sprint-" + $1[0].id, number: $0 + 1, questions: $1) }
    }
}

private extension Array {
    /// 1スプリントの問題数ずつに分ける。
    var inSprints: [[Element]] {
        stride(from: 0, to: count, by: StarterSprint.questionCount).map {
            Array(self[$0..<Swift.min($0 + StarterSprint.questionCount, count)])
        }
    }
}

extension ContentRepository {
    static func loadStarterSpinouts(bundle: Bundle = .main) -> Result<[StarterSpinout], Swift.Error> {
        Result {
            guard let url = bundle.url(forResource: "starter-spinouts", withExtension: "json") else {
                throw Error.missingResource("starter-spinouts")
            }
            let series = try JSONDecoder().decode([StarterSpinout].self, from: Data(contentsOf: url))
            guard Set(series.map(\.id)).count == series.count,
                  series.allSatisfy({ item in
                      !item.steps.isEmpty && item.steps.allSatisfy { !$0.reading.isEmpty && !$0.writing.isEmpty }
                          && item.writingSprints.allSatisfy { $0.questions.count == StarterSprint.questionCount }
                  }) else {
                throw Error.invalidContent
            }
            return series
        }
    }

    /// 本編のステージと、スピンアウトの「読む」。
    static func loadStarterSprints(bundle: Bundle = .main) -> Result<[StarterSprint], Swift.Error> {
        Result {
            let spinouts = try loadStarterSpinouts(bundle: bundle).get()
            // ステージ7からは別のファイル。同じ教材を読むAndroid版が、対応するまで読み込みに失敗しないようにするため。
            let sprints = try ["starter-svo", "starter-advanced-reading"].flatMap { name in
                guard let url = bundle.url(forResource: name, withExtension: "json") else {
                    throw Error.missingResource(name)
                }
                return try JSONDecoder().decode([StarterSprint].self, from: Data(contentsOf: url))
            } + spinouts.flatMap(\.readingSprints)
            let questions = sprints.flatMap(\.questions)
            guard sprints.filter({ $0.stage == .svo }).count >= 2,
                  StarterSprint.Stage.allCases.allSatisfy({ stage in sprints.contains { $0.stage == stage } }),
                  Set(sprints.map(\.id)).count == sprints.count,
                  Set(questions.map(\.id)).count == questions.count,
                  Set(questions.map { $0.chunks.joined(separator: " ") }).count == questions.count,
                  sprints.allSatisfy({ sprint in
                      sprint.questions.count == StarterSprint.questionCount && sprint.questions.allSatisfy { question in
                          (sprint.stage?.chunkCounts ?? StarterSpinout.chunkCounts).contains(question.chunks.count) &&
                          question.chunks.allSatisfy { !$0.isEmpty } &&
                          !question.meaning.isEmpty && !question.check.question.isEmpty &&
                          Set(question.check.choices).count == 3 &&
                          question.check.choices.indices.contains(question.check.answer)
                      }
                  }) else {
                throw Error.invalidContent
            }
            return sprints
        }
    }
}

struct StarterWritingQuestion {
    let id: String
    let chunks: [String]
    let meaning: String
    /// 本編のステージ。スピンアウトと、日本語なしは nil。
    let stage: StarterSprint.Stage?
    let topic: StarterTopic
    /// 正解にする別の語順。なければ省く。
    let acceptedAnswers: [String]?
    /// false なら、解き終えるまで日本語を出さない。
    let showsJapanese: Bool

    var sentence: Sentence {
        Sentence(id: id, text: chunks.joined(separator: " "), translation: meaning, chunks: chunks,
                 level: stage?.rawValue ?? 0, genres: [], verbs: [], prepositions: [], usages: nil, grammar: [],
                 explanation: "", acceptedAnswers: acceptedAnswers, sourceID: nil, standalone: false, vocabulary: nil)
    }
}

extension StarterWritingQuestion: Decodable {
    private enum CodingKeys: String, CodingKey { case id, chunks, meaning, stage, acceptedAnswers }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let stage = try values.decode(StarterSprint.Stage.self, forKey: .stage)
        self.init(id: try values.decode(String.self, forKey: .id),
                  chunks: try values.decode([String].self, forKey: .chunks),
                  meaning: try values.decode(String.self, forKey: .meaning), stage: stage, topic: stage.topic,
                  acceptedAnswers: try values.decodeIfPresent([String].self, forKey: .acceptedAnswers),
                  showsJapanese: true)
    }

    static let noJapaneseTopic = StarterTopic(
        title: "日本語なしで書く", crowned: false, instruction: "", example: "", exampleMeaning: "", hint: "",
        writingInstruction: "日本語は出ません。並んだ単語だけで、意味の通る英文を1つ作ります。大文字の単語から始まります。"
    )

    /// 本編の文を、日本語を出さずに解く問題にする。記録と復習は、元の問題と分ける。
    var withoutJapanese: Self {
        Self(id: "no-japanese-" + id, chunks: chunks, meaning: meaning, stage: nil, topic: Self.noJapaneseTopic,
             acceptedAnswers: acceptedAnswers, showsJapanese: false)
    }
}

struct StarterReadingAssessment: Decodable, Identifiable {
    struct Item: Decodable {
        let id: String
        let stage: StarterSprint.Stage
        let chunks: [String]
        let check: StarterLesson.Check
    }

    static let questionsPerStage = 3
    static let stages: [StarterSprint.Stage] = [.svo, .addedInformation, .thoughts]
    let id: String
    let items: [Item]
}

extension ContentRepository {
    static func loadStarterReadingAssessments(bundle: Bundle = .main) -> Result<[StarterReadingAssessment], Swift.Error> {
        Result {
            let sprints = try loadStarterSprints(bundle: bundle).get()
            let writing = try loadStarterWriting(bundle: bundle).get()
            let pilot = try loadStarterCourse(bundle: bundle).get()
            guard let url = bundle.url(forResource: "starter-reading-assessment", withExtension: "json") else {
                throw Error.missingResource("starter-reading-assessment")
            }
            let forms = try JSONDecoder().decode([StarterReadingAssessment].self, from: Data(contentsOf: url))
            let questions = forms.flatMap(\.items)
            let practice = sprints.flatMap { $0.questions.map { $0.chunks.joined(separator: " ") } }
                + writing.map { $0.sentence.text } + pilot.flatMap { $0.sentences.map(\.english) }
            let practiceTexts = Set(practice.map { normalizedSpacing($0).lowercased() })
            let assessmentTexts = Set(questions.map { normalizedSpacing($0.chunks.joined(separator: " ")).lowercased() })
            guard forms.count >= 2,
                  Set(forms.map(\.id)).count == forms.count,
                  Set(questions.map(\.id)).count == questions.count,
                  assessmentTexts.count == questions.count,
                  assessmentTexts.isDisjoint(with: practiceTexts),
                  forms.allSatisfy({ form in
                      form.items.count == StarterReadingAssessment.stages.count * StarterReadingAssessment.questionsPerStage &&
                      StarterReadingAssessment.stages.allSatisfy { stage in
                          form.items.filter { $0.stage == stage }.count == StarterReadingAssessment.questionsPerStage
                      } && form.items.allSatisfy { question in
                          question.stage.chunkCounts.contains(question.chunks.count)
                              && question.chunks.allSatisfy { !$0.isEmpty }
                              && !question.check.question.isEmpty
                              && question.check.choices.count == 3 && Set(question.check.choices).count == 3
                              && question.check.choices.indices.contains(question.check.answer)
                      }
                  }) else {
                throw Error.invalidContent
            }
            return forms
        }
    }

    /// 本編のステージと、スピンアウトの「書く」。最後に、日本語なしの問題が続く。
    static func loadStarterWriting(bundle: Bundle = .main) -> Result<[StarterWritingQuestion], Swift.Error> {
        Result {
            let spinouts = try loadStarterSpinouts(bundle: bundle).get()
            let main = try ["starter-writing", "starter-advanced-writing"].flatMap { name in
                guard let url = bundle.url(forResource: name, withExtension: "json") else {
                    throw Error.missingResource(name)
                }
                return try JSONDecoder().decode([StarterWritingQuestion].self, from: Data(contentsOf: url))
            }
            guard let url = bundle.url(forResource: "starter-writing-no-japanese", withExtension: "json") else {
                throw Error.missingResource("starter-writing-no-japanese")
            }
            // 並べ方が1つに決まる文だけを選んだ、本編の問題のIDの一覧。
            let selected = try JSONDecoder().decode([String].self, from: Data(contentsOf: url))
            let byID = Dictionary(main.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let noJapanese = selected.compactMap { byID[$0]?.withoutJapanese }
            let questions = main + spinouts.flatMap(\.writingSprints).flatMap(\.questions)
            let byStage = Dictionary(grouping: questions, by: \.stage)
            guard StarterSprint.Stage.allCases.allSatisfy({ stage in
                      byStage[stage]?.count.isMultiple(of: StarterSprint.questionCount) == true
                  }),
                  noJapanese.count == selected.count, Set(selected).count == selected.count,
                  selected.count.isMultiple(of: StarterSprint.questionCount),
                  Set(questions.map(\.id)).count == questions.count,
                  Set(questions.map { $0.sentence.text }).count == questions.count,
                  questions.allSatisfy({ question in
                      (question.stage?.chunkCounts ?? StarterSpinout.chunkCounts).contains(question.chunks.count) &&
                      question.chunks.allSatisfy { !$0.isEmpty } && !question.meaning.isEmpty
                  }) else {
                throw Error.invalidContent
            }
            return questions + noJapanese
        }
    }
}
