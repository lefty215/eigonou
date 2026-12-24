import Foundation

struct Curriculum: Codable {
    let schemaVersion: Int
    let stages: [Stage]
    let sources: [Source]
    let sets: [LessonSet]

    static func load() -> Result<Self, Error> {
        Result {
            guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try decode(Data(contentsOf: url))
        }
    }

    static func decode(_ data: Data) throws -> Self {
        let curriculum = try JSONDecoder().decode(Self.self, from: data)
        guard curriculum.schemaVersion == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return curriculum
    }

    func stage(_ id: String) -> Stage? { stages.first { $0.id == id } }
    func lesson(_ id: String) -> LessonSet? { sets.first { $0.id == id } }
    func practice(for stage: String) -> [LessonSet] {
        sets.filter { $0.kind == .practice && $0.stage == stage }
    }
}

struct Stage: Codable, Identifiable {
    let id: String
    let title: String
    let summary: String
    let icon: String
}

struct Source: Codable, Identifiable {
    let id: String
    let title: String
    let url: URL
}

struct LessonSet: Codable, Identifiable {
    enum Kind: String, Codable { case practice, assessment }

    let id: String
    let kind: Kind
    let title: String
    let stage: String?
    let questions: [Question]
}

struct Question: Codable, Identifiable {
    let id: String
    let stage: String
    let pattern: String
    let conditions: [String]
    let prompt: String
    let choices: [String]
    let correctIndex: Int
    let explanation: String
    let sources: [String]
}

struct Answer: Codable, Identifiable {
    let id: String
    let stage: String
    let isCorrect: Bool
}

struct SessionResult: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let lessonID: String
    let kind: LessonSet.Kind
    let answers: [Answer]

    var correct: Int { answers.filter(\.isCorrect).count }
    var cleared: Bool { kind == .practice && answers.count == 10 && correct >= 9 }
    var percentage: Double { answers.isEmpty ? 0 : Double(correct) / Double(answers.count) }

    func accuracy(for stage: String) -> Double? {
        let measured = answers.filter { $0.stage == stage }
        guard !measured.isEmpty else { return nil }
        return Double(measured.filter(\.isCorrect).count) / Double(measured.count)
    }

    func suggestedStage(in curriculum: Curriculum) -> Stage? {
        // The curriculum order breaks ties. A perfect check returns no remedial stage.
        let scored = curriculum.stages.compactMap { stage in
            accuracy(for: stage.id).map { (stage, $0) }
        }
        guard let weakest = scored.enumerated().min(by: {
            ($0.element.1, $0.offset) < ($1.element.1, $1.offset)
        }), weakest.element.1 < 1 else { return nil }
        return weakest.element.0
    }
}

struct PracticeSession {
    let lesson: LessonSet
    private(set) var index = 0
    private(set) var visibleConditions = 1
    private(set) var selection: Int?
    private(set) var answers: [Answer] = []
    private(set) var result: SessionResult?

    var question: Question { lesson.questions[index] }
    var canAnswer: Bool { result == nil && visibleConditions >= question.conditions.count && selection == nil }

    mutating func revealCondition() {
        guard !canAnswer, selection == nil, result == nil else { return }
        visibleConditions += 1
    }

    mutating func choose(_ choice: Int) {
        guard canAnswer, question.choices.indices.contains(choice) else { return }
        selection = choice
        answers.append(Answer(id: question.id, stage: question.stage, isCorrect: choice == question.correctIndex))
    }

    mutating func advance() -> SessionResult? {
        guard selection != nil, result == nil else { return nil }
        if index == lesson.questions.count - 1 {
            let completed = SessionResult(lessonID: lesson.id, kind: lesson.kind, answers: answers)
            result = completed
            return completed
        }
        index += 1
        visibleConditions = 1
        selection = nil
        return nil
    }
}

struct LearningHistory {
    private(set) var results: [SessionResult]
    private(set) var saveFailed = false
    private let file: URL?

    init(file: URL?) {
        self.file = file
        if let file {
            do {
                results = try JSONDecoder().decode([SessionResult].self, from: Data(contentsOf: file))
            } catch {
                results = []
                saveFailed = (error as? CocoaError)?.code != .fileReadNoSuchFile
            }
        } else {
            results = []
        }
    }

    var checks: [SessionResult] { results.filter { $0.kind == .assessment } }

    func isCleared(_ set: LessonSet) -> Bool { results.contains { $0.lessonID == set.id && $0.cleared } }

    func nextCheck(in curriculum: Curriculum) -> LessonSet? {
        let used = Set(checks.map(\.lessonID))
        return curriculum.sets.first { $0.kind == .assessment && !used.contains($0.id) }
    }

    func missedQuestions(in curriculum: Curriculum) -> [Question] {
        var latest: [String: Bool] = [:]
        for result in results where result.kind == .practice {
            for answer in result.answers { latest[answer.id] = answer.isCorrect }
        }
        return curriculum.sets.filter { $0.kind == .practice }.flatMap(\.questions).filter { latest[$0.id] == false }
    }

    mutating func add(_ result: SessionResult) {
        guard !results.contains(where: { $0.id == result.id }) else { return }
        results.append(result)
        guard let file, !saveFailed else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(results).write(to: file, options: .atomic)
        } catch {
            saveFailed = true
        }
    }
}
