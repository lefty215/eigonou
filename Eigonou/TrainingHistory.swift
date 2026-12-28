import Foundation
import Observation

enum TrainingMode: String, Codable, CaseIterable {
    // 保存データに使う値なので変えない。画面には label を出す。
    case reading = "Reading"
    case writing = "Writing"

    var label: String {
        switch self {
        case .reading: "読む"
        case .writing: "書く"
        }
    }
}

enum SeriesCompletionFilter: String, CaseIterable {
    case all = "すべて"
    case readingIncomplete = "読む 未クリア"
    case readingComplete = "読む クリア済み"
    case writingIncomplete = "書く 未クリア"
    case writingComplete = "書く クリア済み"

    func includes(_ lessonIDs: [String], completed: [TrainingMode: Set<String>]) -> Bool {
        let mode: TrainingMode
        let showCleared: Bool
        switch self {
        case .all: return true
        case .readingIncomplete: (mode, showCleared) = (.reading, false)
        case .readingComplete: (mode, showCleared) = (.reading, true)
        case .writingIncomplete: (mode, showCleared) = (.writing, false)
        case .writingComplete: (mode, showCleared) = (.writing, true)
        }
        let completedInMode = completed[mode, default: []]
        return lessonIDs.allSatisfy(completedInMode.contains) == showCleared
    }
}

enum PerceivedDifficulty: String, Codable, CaseIterable {
    case tooEasy
    case justRight
    case tooHard

    var label: String {
        switch self {
        case .tooEasy: "簡単すぎた"
        case .justRight: "ちょうど良かった"
        case .tooHard: "難しかった"
        }
    }
}

enum DifficultyAxis: String, Codable, CaseIterable {
    case speed
    case vocabulary
    case syntax
    case memoryLoad
    case content

    func label(for difficulty: PerceivedDifficulty) -> String {
        switch (self, difficulty == .tooHard) {
        case (.speed, true): "表示速度が速かった"
        case (.vocabulary, true): "分からない単語があった"
        case (.syntax, true): "英文の構造が難しかった"
        case (.memoryLoad, true): "前のチャンクや文章の内容を忘れた"
        case (.content, true): "話の内容そのものが難しかった"
        case (.speed, false): "表示速度が遅かった"
        case (.vocabulary, false): "単語が簡単だった"
        case (.syntax, false): "英文の構造が簡単だった"
        case (.memoryLoad, false): "文章が短く、内容を覚えておきやすかった"
        case (.content, false): "話の内容が分かりやすかった"
        }
    }
}

struct DifficultyFeedback: Codable {
    let feeling: PerceivedDifficulty
    let reasons: [DifficultyAxis]
    let quizWasEasy: Bool?
}

struct QuizResult: Codable {
    let correctCount: Int
    let questionCount: Int
    let completedAt: Date

    var accuracy: Double { Double(correctCount) / Double(questionCount) }
}

struct TrainingAttempt: Codable {
    struct ReadingConditions: Codable {
        let stages: [ReadingStage]
        let highestChunkLevel: Int
        let automaticPace: AutomaticReadingPace?
    }

    let id: UUID
    let lessonID: String
    let mode: TrainingMode
    let sentenceCount: Int
    let chunkCount: Int
    let highestSyntaxDifficulty: Int
    let reading: ReadingConditions?
    let quiz: QuizResult?
    let finishedAt: Date?
    let feedback: DifficultyFeedback?

    var completedAt: Date? { quiz?.completedAt ?? finishedAt }
}

struct WritingAttempt: Codable {
    struct Check: Codable, Equatable {
        let placedWordCount: Int
        let firstMistakePosition: Int?

        var isCorrect: Bool { firstMistakePosition == nil }
    }

    let id: UUID
    let sentenceID: String
    let wordCount: Int
    let startedAt: Date?
    private(set) var lastCheckedAt: Date?
    private(set) var partialChecks: [Check] = []
    private(set) var finalCheckCount = 0
    private(set) var completionSeconds: Double?

    init(sentenceID: String, wordCount: Int, startedAt: Date = .now) {
        id = UUID()
        self.sentenceID = sentenceID
        self.wordCount = wordCount
        self.startedAt = startedAt
    }

    var isSolved: Bool { completionSeconds != nil }
    var firstFinalCorrect: Bool { isSolved && finalCheckCount == 1 }
    var unassistedFirstCorrect: Bool { firstFinalCorrect && partialChecks.isEmpty }
    /// 途中確認も含めて、一度も間違いが出ずに完成した。
    var solvedWithoutMistake: Bool { firstFinalCorrect && partialChecks.allSatisfy(\.isCorrect) }

    mutating func record(_ check: Check, isFinal: Bool, elapsedSeconds: Double, at date: Date = .now) {
        lastCheckedAt = date
        if isFinal {
            finalCheckCount += 1
            if check.isCorrect { completionSeconds = elapsedSeconds }
        } else {
            partialChecks.append(check)
        }
    }
}

/// 読む練習で1文を読んだ記録。同じ文で「もう一度」や「解説を見る」を押した結果も、同じ記録に足していく。
struct ReadingAttempt: Codable {
    enum Response: String, Codable {
        case understood
        case again
        case explained
        case skipped
    }

    let id: UUID
    let sentenceID: String
    let wordCount: Int
    let answeredAt: Date
    private(set) var responses: [Response]

    init(sentence: Sentence, response: Response, answeredAt: Date = .now) {
        id = UUID()
        sentenceID = sentence.id
        wordCount = LevelProgress.wordCount(sentence.text)
        self.answeredAt = answeredAt
        responses = [response]
    }

    /// 最初の1回で分かった文だけを「読めた」とする。
    var isRead: Bool { responses.first == .understood }

    mutating func record(_ response: Response) { responses.append(response) }
}

struct SubjectAttempt: Codable {
    let id: UUID
    let questionID: String
    let kind: SubjectKind
    let selectedAnswer: Int
    let isCorrect: Bool
    let answeredAt: Date
    let responseSeconds: Double
}

/// スターターのスプリントと復習で解いた1問。
struct StarterAttempt: Codable {
    let id: UUID
    let questionID: String
    let mode: TrainingMode
    let isCorrect: Bool
    let answeredAt: Date

    init(questionID: String, mode: TrainingMode, isCorrect: Bool, answeredAt: Date = .now) {
        id = UUID()
        self.questionID = questionID
        self.mode = mode
        self.isCorrect = isCorrect
        self.answeredAt = answeredAt
    }
}

enum AnalyticsPeriod: String, CaseIterable, Identifiable {
    case week = "7日間"
    case month = "30日間"
    case quarter = "90日間"
    case all = "全期間"

    var id: Self { self }

    var dayCount: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .quarter: 90
        case .all: nil
        }
    }
}

struct DailyTrainingHistory {
    struct Day: Identifiable {
        let date: Date
        var readingLessons = 0
        var readingSentences = 0
        var readingQuizCorrect = 0
        var readingQuizQuestions = 0
        var writing: [WritingAttempt] = []
        var subject: [SubjectAttempt] = []
        var starter: [StarterAttempt] = []

        var starterAccuracy: Double? {
            guard !starter.isEmpty else { return nil }
            return Double(starter.count(where: \.isCorrect)) / Double(starter.count)
        }

        var subjectAccuracy: Double? {
            guard !subject.isEmpty else { return nil }
            return Double(subject.count(where: \.isCorrect)) / Double(subject.count)
        }

        var subjectAverageSeconds: Double? {
            guard !subject.isEmpty else { return nil }
            return subject.reduce(0) { $0 + $1.responseSeconds } / Double(subject.count)
        }


        var subjectMedianSeconds: Double? {
            let times = subject.map(\.responseSeconds).sorted()
            guard !times.isEmpty else { return nil }
            let middle = times.count / 2
            return times.count.isMultiple(of: 2) ? (times[middle - 1] + times[middle]) / 2 : times[middle]
        }

        var id: Date { date }
        var writingStatistics: WritingStatistics { WritingStatistics(attempts: writing) }
        var readingQuizAccuracy: Double? {
            guard readingQuizQuestions > 0 else { return nil }
            return Double(readingQuizCorrect) / Double(readingQuizQuestions)
        }
    }

    let days: [Day]

    init(lessons: [TrainingAttempt], writing: [WritingAttempt], subject: [SubjectAttempt] = [],
         starter: [StarterAttempt] = [], period: AnalyticsPeriod,
         now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        var grouped: [Date: Day] = [:]
        for attempt in lessons where attempt.mode == .reading {
            guard let completedAt = attempt.completedAt, completedAt <= now else { continue }
            let date = calendar.startOfDay(for: completedAt)
            var day = grouped[date, default: Day(date: date)]
            day.readingLessons += 1
            day.readingSentences += attempt.sentenceCount
            day.readingQuizCorrect += attempt.quiz?.correctCount ?? 0
            day.readingQuizQuestions += attempt.quiz?.questionCount ?? 0
            grouped[date] = day
        }
        for attempt in writing {
            guard let startedAt = attempt.startedAt, startedAt <= now else { continue }
            let date = calendar.startOfDay(for: startedAt)
            grouped[date, default: Day(date: date)].writing.append(attempt)
        }

        for attempt in subject where attempt.answeredAt <= now {
            let date = calendar.startOfDay(for: attempt.answeredAt)
            grouped[date, default: Day(date: date)].subject.append(attempt)
        }

        for attempt in starter where attempt.answeredAt <= now {
            let date = calendar.startOfDay(for: attempt.answeredAt)
            grouped[date, default: Day(date: date)].starter.append(attempt)
        }

        let start: Date
        if let count = period.dayCount {
            let date = calendar.date(byAdding: .day, value: 1 - count, to: today) ?? today
            start = calendar.startOfDay(for: date)
        } else {
            start = grouped.keys.min() ?? today
        }
        var cursor = start
        var result: [Day] = []
        while cursor <= today {
            result.append(grouped[cursor, default: Day(date: cursor)])
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = calendar.startOfDay(for: nextDay)
        }
        days = result
    }
}

struct WritingStatistics {
    let attempts: [WritingAttempt]

    var finalAccuracy: Double? {
        let checks = attempts.reduce(0) { $0 + $1.finalCheckCount }
        return Self.ratio(attempts.count(where: \.isSolved), checks)
    }

    var firstFinalAccuracy: Double? {
        Self.ratio(attempts.count(where: \.firstFinalCorrect), finalAttemptCount)
    }

    var unassistedFirstAccuracy: Double? {
        Self.ratio(attempts.count(where: \.unassistedFirstCorrect), finalAttemptCount)
    }

    var averageCompletionSeconds: Double? {
        let times = attempts.compactMap(\.completionSeconds)
        return times.isEmpty ? nil : times.reduce(0, +) / Double(times.count)
    }

    var averagePartialChecks: Double? {
        Self.ratio(attempts.reduce(0) { $0 + $1.partialChecks.count }, attempts.count)
    }

    private var finalAttemptCount: Int { attempts.count { $0.finalCheckCount > 0 } }

    private static func ratio(_ numerator: Int, _ denominator: Int) -> Double? {
        guard denominator > 0 else { return nil }
        return Double(numerator) / Double(denominator)
    }
}

/// 英文の単語数で分けたレベルごとの、読めた率・正答率の移り変わり。
struct LevelProgress: Identifiable {
    struct Answer {
        let date: Date?
        let wordCount: Int
        let isCorrect: Bool
    }

    enum Unit: String, CaseIterable, Identifiable {
        case fifty = "50問ごと"
        case week = "週ごと"
        case day = "日ごと"

        var id: Self { self }
        /// 週ごと・日ごとで表示する区切りの数。50問ごとは、たまった分をすべて出す。
        var slotCount: Int? {
            switch self {
            case .fifty: nil
            case .week: 6
            case .day: 7
            }
        }
    }

    struct Point: Identifiable {
        let slot: Int
        let percent: Int
        var id: Int { slot }
    }

    static let groupSize = 50

    /// そのレベルの最小の単語数。
    let id: Int
    let count: Int
    /// 取り組んだ文すべての率。
    let percent: Int
    let points: [Point]

    var label: String { Self.label(id) }

    static func label(_ id: Int) -> String {
        switch id {
        case 21: "21語以上"
        case 16: "16〜20語"
        case 11: "11〜15語"
        default: "\(id)語"
        }
    }

    /// 「—」のような記号だけの区切りは単語に数えない。
    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count { $0.contains { $0.isLetter || $0.isNumber } }
    }

    /// 記号だけの区切りを含む文の、正しい単語数。
    static func correctedCounts(_ sentences: [Sentence]) -> [String: Int] {
        sentences.reduce(into: [:]) { counts, sentence in
            let count = wordCount(sentence.text)
            if count != sentence.text.split(whereSeparator: \.isWhitespace).count { counts[sentence.id] = count }
        }
    }

    static func levelID(wordCount: Int) -> Int {
        switch wordCount {
        case 21...: 21
        case 16...: 16
        case 11...: 11
        default: max(1, wordCount)
        }
    }

    static func answers(reading: [ReadingAttempt]) -> [Answer] {
        reading.map { Answer(date: $0.answeredAt, wordCount: $0.wordCount, isCorrect: $0.isRead) }
    }

    /// 最後まで並べて答え合わせした文だけを数える。
    /// 以前の記録は記号も単語に数えていたので、correctedCounts（文IDごとの単語数）があればそちらを使う。
    static func answers(writing: [WritingAttempt], correctedCounts: [String: Int] = [:]) -> [Answer] {
        writing.filter { $0.finalCheckCount > 0 }.map {
            Answer(date: $0.startedAt ?? $0.lastCheckedAt, wordCount: correctedCounts[$0.sentenceID] ?? $0.wordCount, isCorrect: $0.solvedWithoutMistake)
        }
    }

    /// 主語とスターターの記録には単語数がないので、教材の英文から数える。教材から外れた問題は数えない。
    static func answers(subject: [SubjectAttempt], questions: [SubjectQuestion]) -> [Answer] {
        let counts = Dictionary(questions.map { ($0.id, wordCount($0.sentence)) }, uniquingKeysWith: { first, _ in first })
        return subject.compactMap { attempt in
            counts[attempt.questionID].map { Answer(date: attempt.answeredAt, wordCount: $0, isCorrect: attempt.isCorrect) }
        }
    }

    static func starterCounts(sprints: [StarterSprint], writing: [StarterWritingQuestion]) -> [String: Int] {
        let texts = sprints.flatMap(\.questions).map { ($0.id, $0.chunks) } + writing.map { ($0.id, $0.chunks) }
        // 2〜3文の話は、一番長い1文の長さで数える。
        func longestSentence(_ chunks: [String]) -> Int {
            let endings = CharacterSet(charactersIn: ".?!")
            return chunks.joined(separator: " ").components(separatedBy: endings).map(wordCount).max() ?? 0
        }
        return Dictionary(texts.map { ($0.0, longestSentence($0.1)) }, uniquingKeysWith: { first, _ in first })
    }

    static func answers(starter: [StarterAttempt], counts: [String: Int]) -> [Answer] {
        starter.compactMap { attempt in
            counts[attempt.questionID].map { Answer(date: attempt.answeredAt, wordCount: $0, isCorrect: attempt.isCorrect) }
        }
    }

    static func levels(from answers: [Answer], unit: Unit, now: Date = .now, calendar: Calendar = .current) -> [Self] {
        Dictionary(grouping: answers) { levelID(wordCount: $0.wordCount) }
            .map { id, answers in
                let slots = slots(answers, unit: unit, now: now, calendar: calendar)
                return Self(id: id, count: answers.count, percent: percent(answers), points: slots.map { slot, group in
                    Point(slot: slot, percent: percent(group))
                }.sorted { $0.slot < $1.slot })
            }
            .sorted { $0.id < $1.id }
    }

    /// 区切りごとの取り組んだ文の数。レベルは分けない。
    static func volumes(from answers: [Answer], unit: Unit, now: Date = .now, calendar: Calendar = .current) -> [Int: Int] {
        slots(answers, unit: unit, now: now, calendar: calendar).mapValues(\.count)
    }

    private static func percent(_ answers: [Answer]) -> Int {
        Int((Double(answers.count(where: \.isCorrect)) / Double(answers.count) * 100).rounded())
    }

    private static func slots(_ answers: [Answer], unit: Unit, now: Date, calendar: Calendar) -> [Int: [Answer]] {
        guard let slotCount = unit.slotCount else {
            let ordered = answers.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
            // 最後の区切りは、50問に届いていなくても出す。
            return Dictionary(grouping: ordered.indices) { $0 / groupSize }.mapValues { $0.map { ordered[$0] } }
        }
        func start(_ date: Date) -> Date {
            unit == .week ? calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date : calendar.startOfDay(for: date)
        }
        let current = start(now)
        let slots = Dictionary(grouping: answers.filter { $0.date != nil }) { answer in
            let days = calendar.dateComponents([.day], from: start(answer.date ?? now), to: current).day ?? 0
            return slotCount - 1 - (unit == .week ? Int((Double(days) / 7).rounded()) : days)
        }
        return slots.filter { (0..<slotCount).contains($0.key) }
    }
}

/// 練習の記録だけで上下する、読む・書くそれぞれのレベル。保存した記録を古い順に加えて求める。
/// 長い文が読めたら、それより短いレベルも読めたと数える。読めなかった文は、その文のレベルだけに数える。
struct PracticeLevel {
    /// 直近何文で見るか、上がる文数、下がる文数（いずれも仮）。
    static let windowSize = 50
    static let promotionCount = 45
    static let demotionCount = 35
    /// 4語以下の文は、まとめて最初のレベルに数える。そのレベルには、読めた文がすべて入る。
    static let ids = Array(4...10) + [11, 16, 21]

    /// 数える文を表す言葉。
    static func sourceLabel(_ id: Int) -> String { id == ids[0] ? "英文" : "\(id)語以上の文" }

    struct Change: Identifiable {
        let id = UUID()
        let isPromotion: Bool
        /// 変化のもとになったレベルと、直近で読めた（正解した）文数。
        let sourceID: Int
        let correctCount: Int
        let level: PracticeLevel
    }

    /// あるレベルに初めて着いてから、初めてその上に着くまでに解いた文の数。
    struct Promotion {
        let level: Int
        let sentences: Int
    }

    private(set) var current = ids[0]
    private(set) var highest = ids[0]
    private(set) var promotions: [Promotion] = []
    /// 今の最高レベルに着いてから解いた文の数。
    private var sentencesSinceHighest = 0
    private var recent: [Int: [Bool]] = [:]

    init(answers: [LevelProgress.Answer] = []) {
        for answer in answers.sorted(by: { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }) { add(answer) }
    }

    var next: Int? { Self.neighbor(of: current, by: 1) }
    var answeredCount: Int { recent[current, default: []].count }
    var correctCount: Int { correctCount(at: current) }
    var progress: Double { min(1, Double(correctCount) / Double(Self.promotionCount)) }

    @discardableResult
    mutating func add(_ answer: LevelProgress.Answer) -> Change? {
        let id = max(Self.ids[0], LevelProgress.levelID(wordCount: answer.wordCount))
        for level in answer.isCorrect ? Self.ids.filter({ $0 <= id }) : [id] {
            recent[level] = Array((recent[level, default: []] + [answer.isCorrect]).suffix(Self.windowSize))
        }
        sentencesSinceHighest += 1
        if answer.isCorrect,
           let passed = Self.ids.last(where: { $0 >= current && $0 <= id && $0 != Self.ids.last && correctCount(at: $0) >= Self.promotionCount }),
           let next = Self.neighbor(of: passed, by: 1) {
            current = next
            if next > highest {
                promotions.append(Promotion(level: highest, sentences: sentencesSinceHighest))
                sentencesSinceHighest = 0
                highest = next
            }
            return Change(isPromotion: true, sourceID: passed, correctCount: correctCount(at: passed), level: self)
        }
        // 合格したはずのレベルで読めなくなったときだけ下げる。
        if !answer.isCorrect, id == Self.neighbor(of: current, by: -1), recent[id]?.count == Self.windowSize, correctCount(at: id) < Self.demotionCount {
            current = id
            return Change(isPromotion: false, sourceID: id, correctCount: correctCount(at: id), level: self)
        }
        return nil
    }

    private func correctCount(at id: Int) -> Int { recent[id, default: []].count { $0 } }

    private static func neighbor(of id: Int, by offset: Int) -> Int? {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return nil }
        return ids[index + offset]
    }
}

/// 読む・書くの今のレベル。ブックとスターターの答えを合わせて数える。
@MainActor
@Observable
final class LevelTracker {
    static let shared = LevelTracker()

    private(set) var levels: [TrainingMode: PracticeLevel] = [:]
    /// 知らせていない昇格・降格。
    var change: (mode: TrainingMode, change: PracticeLevel.Change)?
    @ObservationIgnored private var starterCounts: [String: Int] = [:]

    private init() {}

    /// 保存した記録から求める。このときの上下は知らせない。
    func load(sentences: [Sentence], sprints: [StarterSprint], writing questions: [StarterWritingQuestion]) {
        guard levels.count < TrainingMode.allCases.count else { return }
        let history = TrainingHistoryRepository()
        starterCounts = LevelProgress.starterCounts(sprints: sprints, writing: questions)
        guard let reading = try? history.loadReading().attempts, let writing = try? history.loadWriting().attempts,
              let starter = try? history.loadStarter().attempts else { return }
        func starterAnswers(_ mode: TrainingMode) -> [LevelProgress.Answer] {
            LevelProgress.answers(starter: starter.filter { $0.mode == mode }, counts: starterCounts)
        }
        levels[.reading] = PracticeLevel(answers: LevelProgress.answers(reading: reading) + starterAnswers(.reading))
        levels[.writing] = PracticeLevel(answers: LevelProgress.answers(
            writing: writing, correctedCounts: LevelProgress.correctedCounts(sentences)) + starterAnswers(.writing))
    }

    func add(_ answers: [LevelProgress.Answer], mode: TrainingMode) {
        for answer in answers {
            if let change = levels[mode]?.add(answer) { self.change = (mode, change) }
        }
        if change?.change.isPromotion == true {
            PromotionGuide.shared.sync()
            ReviewRequest.shared.notePromotion(total: levels.values.reduce(0) { $0 + $1.promotions.count })
        }
    }

    func add(_ attempt: StarterAttempt) {
        add(LevelProgress.answers(starter: [attempt], counts: starterCounts), mode: attempt.mode)
    }
}

struct TrainingHistoryRepository {
    private let directory: URL?

    init(directory: URL? = nil) {
        self.directory = directory
    }

    func save(_ attempt: TrainingAttempt) throws {
        let folder = try historyDirectory()
        try save(attempt, id: attempt.id, in: folder)
    }

    func save(_ attempt: WritingAttempt) throws {
        let folder = try historyDirectory().appendingPathComponent("Writing", isDirectory: true)
        try save(attempt, id: attempt.id, in: folder)
    }

    func save(_ attempt: ReadingAttempt) throws {
        let folder = try historyDirectory().appendingPathComponent("Reading", isDirectory: true)
        try save(attempt, id: attempt.id, in: folder)
    }

    func save(_ attempt: SubjectAttempt) throws {
        let folder = try historyDirectory().appendingPathComponent("Subject", isDirectory: true)
        try save(attempt, id: attempt.id, in: folder)
    }

    func save(_ attempt: StarterAttempt) throws {
        let folder = try historyDirectory().appendingPathComponent("Starter", isDirectory: true)
        try save(attempt, id: attempt.id, in: folder)
    }

    private func save<T: Encodable>(_ attempt: T, id: UUID, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let file = folder.appendingPathComponent(id.uuidString).appendingPathExtension("json")
        try encoder.encode(attempt).write(to: file, options: .atomic)
    }

    func load() throws -> (attempts: [TrainingAttempt], unreadableCount: Int) {
        let files = try historyFiles(in: historyDirectory())
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let attempts = files.compactMap { file -> TrainingAttempt? in
            guard let attempt = try? decoder.decode(TrainingAttempt.self, from: Data(contentsOf: file)),
                  attempt.completedAt != nil else { return nil }
            return attempt
        }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        return (attempts, files.count - attempts.count)
    }

    func completedLessonIDsByMode() throws -> [TrainingMode: Set<String>] {
        try load().attempts.reduce(into: [:]) { ids, attempt in
            ids[attempt.mode, default: []].insert(attempt.lessonID)
        }
    }

    func loadWriting() throws -> (attempts: [WritingAttempt], unreadableCount: Int) {
        let files = try historyFiles(in: historyDirectory().appendingPathComponent("Writing", isDirectory: true))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let attempts = files.compactMap { file in
            try? decoder.decode(WritingAttempt.self, from: Data(contentsOf: file))
        }
        return (attempts, files.count - attempts.count)
    }

    func loadReading() throws -> (attempts: [ReadingAttempt], unreadableCount: Int) {
        let files = try historyFiles(in: historyDirectory().appendingPathComponent("Reading", isDirectory: true))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let attempts = files.compactMap { file in
            try? decoder.decode(ReadingAttempt.self, from: Data(contentsOf: file))
        }
        return (attempts, files.count - attempts.count)
    }

    func loadSubject() throws -> (attempts: [SubjectAttempt], unreadableCount: Int) {
        let files = try historyFiles(in: historyDirectory().appendingPathComponent("Subject", isDirectory: true))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let attempts = files.compactMap { file in
            try? decoder.decode(SubjectAttempt.self, from: Data(contentsOf: file))
        }
        return (attempts, files.count - attempts.count)
    }

    func loadStarter() throws -> (attempts: [StarterAttempt], unreadableCount: Int) {
        let files = try historyFiles(in: historyDirectory().appendingPathComponent("Starter", isDirectory: true))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let attempts = files.compactMap { file in
            try? decoder.decode(StarterAttempt.self, from: Data(contentsOf: file))
        }
        return (attempts, files.count - attempts.count)
    }

    private func historyFiles(in folder: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        ).filter { $0.pathExtension == "json" }
    }

    private func historyDirectory() throws -> URL {
        try directory ?? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appendingPathComponent("TrainingHistory", isDirectory: true)
    }
}
