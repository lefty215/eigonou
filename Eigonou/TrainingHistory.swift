import Foundation

enum TrainingMode: String, Codable, CaseIterable {
    case reading = "Reading"
    case writing = "Writing"
}

enum PerceivedDifficulty: String, Codable, CaseIterable {
    case tooEasy
    case justRight
    case tooHard

    var label: String {
        switch self {
        case .tooEasy: "Too easy\n簡単すぎた"
        case .justRight: "Just right\nちょうど良かった"
        case .tooHard: "Too hard\n難しかった"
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

struct TrainingHistoryRepository {
    private let directory: URL?

    init(directory: URL? = nil) {
        self.directory = directory
    }

    func save(_ attempt: TrainingAttempt) throws {
        let folder = try historyDirectory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let file = folder.appendingPathComponent(attempt.id.uuidString).appendingPathExtension("json")
        try encoder.encode(attempt).write(to: file, options: .atomic)
    }

    func load() throws -> (attempts: [TrainingAttempt], unreadableCount: Int) {
        let folder = try historyDirectory()
        guard FileManager.default.fileExists(atPath: folder.path) else { return ([], 0) }
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        ).filter { $0.pathExtension == "json" }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let attempts = files.compactMap { file -> TrainingAttempt? in
            guard let attempt = try? decoder.decode(TrainingAttempt.self, from: Data(contentsOf: file)),
                  attempt.completedAt != nil else { return nil }
            return attempt
        }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        return (attempts, files.count - attempts.count)
    }

    private func historyDirectory() throws -> URL {
        try directory ?? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appendingPathComponent("TrainingHistory", isDirectory: true)
    }
}
