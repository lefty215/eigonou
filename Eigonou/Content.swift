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
        self.sentences = sentences
        self.stories = stories
        self.categories = categories
        self.basicVocabulary = Set((vocabulary.lemmas + vocabulary.supplementaryLemmas).map { $0.lowercased() })
        self.lessons = lessons
        self.series = series
        self.featured = featured
        let lessonsByID = Dictionary(uniqueKeysWithValues: lessons.map { ($0.id, $0) })
        self.lessonsByID = lessonsByID
        self.lessonSentences = Dictionary(uniqueKeysWithValues: lessonSentences.map { ($0.id, $0) })
        let wordCounts = Dictionary(uniqueKeysWithValues: lessonSentences.map { ($0.id, LevelProgress.wordCount($0.text)) })
        self.averageWords = Dictionary(uniqueKeysWithValues: (series + featured).map { series in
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

struct StarterSprint: Decodable, Identifiable {
    enum Stage: Int, Decodable, CaseIterable, Hashable {
        case svo = 1
        case addedInformation = 2
        case thoughts = 3
        case reasons = 4
        case describing = 5
        case purpose = 6

        var title: String {
            switch self {
            case .svo: "ステージ1　誰が何をする"
            case .addedInformation: "ステージ2　場所・時間"
            case .thoughts: "ステージ3　思っていること"
            case .reasons: "ステージ4　理由をつなぐ"
            case .describing: "ステージ5　後ろから説明する"
            case .purpose: "ステージ6　目的を足す"
            }
        }

        var chunkCount: Int { self == .svo ? 3 : 4 }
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
    let stage: Stage
    let title: String
    let questions: [Question]
}

extension ContentRepository {
    static func loadStarterSprints(bundle: Bundle = .main) -> Result<[StarterSprint], Swift.Error> {
        Result {
            guard let url = bundle.url(forResource: "starter-svo", withExtension: "json") else {
                throw Error.missingResource("starter-svo")
            }
            let sprints = try JSONDecoder().decode([StarterSprint].self, from: Data(contentsOf: url))
            let questions = sprints.flatMap(\.questions)
            guard sprints.filter({ $0.stage == .svo }).count >= 2,
                  StarterSprint.Stage.allCases.allSatisfy({ stage in sprints.contains { $0.stage == stage } }),
                  Set(sprints.map(\.id)).count == sprints.count,
                  Set(questions.map(\.id)).count == questions.count,
                  Set(questions.map { $0.chunks.joined(separator: " ") }).count == questions.count,
                  sprints.allSatisfy({ sprint in
                      sprint.questions.count == StarterSprint.questionCount && sprint.questions.allSatisfy { question in
                          question.chunks.count == sprint.stage.chunkCount &&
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

struct StarterWritingQuestion: Decodable {
    let id: String
    let chunks: [String]
    let meaning: String
    let stage: StarterSprint.Stage

    var sentence: Sentence {
        Sentence(id: id, text: chunks.joined(separator: " "), translation: meaning, chunks: chunks,
                 level: stage.rawValue, genres: [], verbs: [], prepositions: [], usages: nil, grammar: [],
                 explanation: "", acceptedAnswers: nil, sourceID: nil, standalone: false, vocabulary: nil)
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
                          question.chunks.count == question.stage.chunkCount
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

    static func loadStarterWriting(bundle: Bundle = .main) -> Result<[StarterWritingQuestion], Swift.Error> {
        Result {
            guard let url = bundle.url(forResource: "starter-writing", withExtension: "json") else {
                throw Error.missingResource("starter-writing")
            }
            let questions = try JSONDecoder().decode([StarterWritingQuestion].self, from: Data(contentsOf: url))
            let byStage = Dictionary(grouping: questions, by: \.stage)
            guard StarterSprint.Stage.allCases.allSatisfy({ stage in
                      byStage[stage]?.count.isMultiple(of: StarterSprint.questionCount) == true
                  }),
                  Set(questions.map(\.id)).count == questions.count,
                  Set(questions.map { $0.sentence.text }).count == questions.count,
                  questions.allSatisfy({ question in
                      question.chunks.count == question.stage.chunkCount &&
                      question.chunks.allSatisfy { !$0.isEmpty } && !question.meaning.isEmpty
                  }) else {
                throw Error.invalidContent
            }
            return questions
        }
    }
}
