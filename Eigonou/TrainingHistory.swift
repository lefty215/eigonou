import Foundation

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
