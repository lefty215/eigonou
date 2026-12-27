import Foundation

enum ReadingStage: Int, CaseIterable, Codable, Identifiable {
    case cumulative = 1
    case single
    case timed

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .cumulative: "残しながら読む"
        case .single: "一つずつ読む"
        case .timed: "自動で読む"
        }
    }
}

struct AutomaticReadingPace: Codable {
    static let standard = Self(minimumSeconds: 2, baseSeconds: 0.8, secondsPerWord: 0.4)

    let minimumSeconds: Double
    let baseSeconds: Double
    let secondsPerWord: Double

    func seconds(forWordCount wordCount: Int) -> Double {
        max(minimumSeconds, baseSeconds + secondsPerWord * Double(wordCount))
    }
}

struct ReadingSession {
    let sentence: Sentence
    let stage: ReadingStage
    private let sharedWordCount: Int
    private(set) var index: Int
    private(set) var phase: Phase

    enum Phase: Equatable {
        case ready
        case reading
        case judging
        case explanation
    }

    init(sentence: Sentence, stage: ReadingStage, after previous: Sentence? = nil,
         startingAtChunk: Int? = nil, skipSharedPrefix: Bool = true) {
        self.sentence = sentence
        self.stage = stage
        let sharedWordCount = skipSharedPrefix ? Self.sharedPrefixWordCount(in: sentence, after: previous) : 0
        self.sharedWordCount = sharedWordCount
        let startIndex = startingAtChunk ?? Self.firstUnreadChunk(in: sentence, sharedWordCount: sharedWordCount)
        index = startIndex
        if stage == .timed {
            phase = previous == nil ? .ready : .reading
        } else {
            phase = startIndex == sentence.chunks.count - 1 ? .judging : .reading
        }
    }

    var level: Int { index + 1 }

    var automaticDisplaySeconds: Double {
        let wordCount = sentence.chunks[index].split(whereSeparator: \.isWhitespace).count
        return AutomaticReadingPace.standard.seconds(forWordCount: wordCount)
    }

    private static func sharedPrefixWordCount(in sentence: Sentence, after previous: Sentence?) -> Int {
        guard let previous, previous.level < sentence.level else { return 0 }

        let sentenceEnd = CharacterSet(charactersIn: ".!?…")
        let oldWords = previous.text.trimmingCharacters(in: sentenceEnd).split(whereSeparator: \.isWhitespace)
        let newWords = sentence.text.trimmingCharacters(in: sentenceEnd).split(whereSeparator: \.isWhitespace)
        return zip(oldWords, newWords).prefix { $0.0 == $0.1 }.count
    }

    private static func firstUnreadChunk(in sentence: Sentence, sharedWordCount: Int) -> Int {
        var wordsSeen = 0
        for (index, chunk) in sentence.chunks.dropLast().enumerated() {
            wordsSeen += chunk.split(whereSeparator: \.isWhitespace).count
            if wordsSeen > sharedWordCount { return index }
        }
        return sentence.chunks.count - 1
    }

    mutating func showExplanation() {
        guard phase == .judging else { return }
        phase = .explanation
    }

    var visibleChunks: [String] {
        guard phase == .reading || (phase == .judging && stage != .timed) else { return [] }
        switch stage {
        case .cumulative: return Array(sentence.chunks[...index])
        case .single, .timed: return [sentence.chunks[index]]
        }
    }

    var firstNewWordIndex: Int? {
        guard stage == .cumulative else { return nil }
        let earlierWordCount = sentence.chunks.prefix(index).reduce(0) { count, chunk in
            count + chunk.split(whereSeparator: \.isWhitespace).count
        }
        let start = max(earlierWordCount, sharedWordCount)
        return start > 0 ? start : nil
    }

    private var isFinalChunk: Bool { index == sentence.chunks.count - 1 }

    mutating func startTimedReading() {
        guard phase == .ready else { return }
        phase = .reading
    }

    mutating func advance(automatically: Bool) {
        guard phase == .reading, automatically == (stage == .timed) else { return }
        if isFinalChunk {
            phase = .judging
        } else {
            index += 1
            if stage != .timed && isFinalChunk {
                phase = .judging
            }
        }
    }
}

struct WritingSession {
    struct Word: Identifiable, Equatable {
        let id: Int
        let text: String
    }

    struct Feedback {
        let check: WritingAttempt.Check
        let isFinal: Bool
    }

    let sentence: Sentence
    let words: [Word]
    private let answers: [[String]]
    private let startedAt = ContinuousClock.now
    private(set) var selected: [Word] = []
    private(set) var feedback: Feedback?
    private(set) var attempt: WritingAttempt

    init(sentence: Sentence) {
        self.sentence = sentence
        let original = Self.words(in: sentence.text).enumerated().map { Word(id: $0.offset, text: $0.element) }
        let expected = original.map { $0.text.lowercased() }
        let expectedWords = expected.sorted()
        let alternatives = (sentence.acceptedAnswers ?? []).map {
            Self.words(in: $0).map { $0.lowercased() }
        }.filter { $0.sorted() == expectedWords }
        answers = [expected] + alternatives
        attempt = WritingAttempt(sentenceID: sentence.id, wordCount: LevelProgress.wordCount(sentence.text))
        let shuffled = original.shuffled()
        if shuffled == original, original.count > 1 {
            words = Array(shuffled.dropFirst()) + [shuffled[0]]
        } else {
            words = shuffled
        }
    }

    var available: [Word] { words.filter { !selected.contains($0) } }
    var canCheck: Bool { !selected.isEmpty && !attempt.isSolved }

    mutating func select(_ word: Word) {
        guard available.contains(word), !attempt.isSolved else { return }
        selected.append(word)
        feedback = nil
    }

    mutating func remove(_ word: Word) {
        guard !attempt.isSolved, let index = selected.firstIndex(of: word) else { return }
        selected.remove(at: index)
        feedback = nil
    }

    mutating func move(_ word: Word, by offset: Int) {
        guard !attempt.isSolved, let index = selected.firstIndex(of: word),
              selected.indices.contains(index + offset), offset != 0 else { return }
        selected.remove(at: index)
        selected.insert(word, at: index + offset)
        feedback = nil
    }

    mutating func reset() {
        guard !attempt.isSolved else { return }
        selected.removeAll()
        feedback = nil
    }

    mutating func check() {
        guard canCheck else { return }
        let placed = selected.map { $0.text.lowercased() }
        let matchingCount = answers.reduce(0) { longest, answer in
            max(longest, zip(placed, answer).prefix { $0.0 == $0.1 }.count)
        }
        let check = WritingAttempt.Check(placedWordCount: placed.count,
                                         firstMistakePosition: matchingCount < placed.count ? matchingCount + 1 : nil)
        let isFinal = selected.count == words.count
        let elapsed = startedAt.duration(to: .now).components
        attempt.record(check, isFinal: isFinal,
                       elapsedSeconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
        feedback = Feedback(check: check, isFinal: isFinal)
    }

    /// 句読点を外す。文が2つ以上あるときは、文の終わりが分かるように、途中のピリオドなどを残す。
    private static func words(in text: String) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return words.enumerated().map { index, word in
            let trimmed = trimPunctuation(word)
            guard index + 1 < words.count, words[index + 1].first?.isUppercase == true,
                  let end = word.last, ".?!".contains(end) else { return trimmed }
            return trimmed + String(end)
        }
    }

    private static func trimPunctuation(_ word: String) -> String {
        let trimmed = word.trimmingCharacters(in: .punctuationCharacters)
        return trimmed.isEmpty ? word : trimmed
    }
}

struct StarterSprintSession {
    enum Phase: Equatable {
        case ready, reading, check, feedback, finished
    }

    let sprint: StarterSprint
    private(set) var phase: Phase = .ready
    private(set) var questionIndex = 0
    private(set) var chunkIndex = 0
    private(set) var answer: Int?
    private(set) var score = 0
    var knowsWords = false
    private(set) var understoodMeaning = false

    var question: StarterSprint.Question { sprint.questions[questionIndex] }
    var isLastChunk: Bool { chunkIndex == question.chunks.count - 1 }
    var passed: Bool { phase == .finished && score >= StarterSprint.passingScore }

    mutating func start() {
        guard phase == .ready else { return }
        phase = .reading
    }

    mutating func advanceChunk() {
        guard phase == .reading, !isLastChunk else { return }
        chunkIndex += 1
    }

    mutating func showQuestion(understoodMeaning: Bool) {
        guard phase == .reading, isLastChunk else { return }
        self.understoodMeaning = understoodMeaning
        phase = .check
    }

    mutating func submit(_ choice: Int) {
        guard phase == .check, question.check.choices.indices.contains(choice) else { return }
        answer = choice
        if choice == question.check.answer { score += 1 }
        phase = .feedback
    }

    mutating func advanceQuestion() {
        guard phase == .feedback else { return }
        if questionIndex == sprint.questions.count - 1 {
            phase = .finished
        } else {
            questionIndex += 1
            chunkIndex = 0
            answer = nil
            knowsWords = false
            understoodMeaning = false
            phase = .reading
        }
    }
}

struct StarterWritingSprintSession {
    let questions: [StarterWritingQuestion]
    private(set) var attempts: [WritingAttempt] = []

    var question: StarterWritingQuestion? {
        questions.indices.contains(attempts.count) ? questions[attempts.count] : nil
    }

    var score: Int { attempts.filter(\.firstFinalCorrect).count }
    var passed: Bool { question == nil && score >= StarterSprint.passingScore }

    mutating func advance(with attempt: WritingAttempt) {
        guard attempt.sentenceID == question?.id, attempt.finalCheckCount > 0 else { return }
        attempts.append(attempt)
    }
}

/// スターターで間違えた問題を、日をおいて出し直すための記録。
struct StarterReviewQueue: Codable {
    struct Item: Codable {
        let id: String
        /// `intervals` の何番目の復習を待っているか。
        let step: Int
        let due: Date
    }

    static let storageKey = "starterReviewQueue"
    /// 復習を出すまでの日数（仮）。すべて正解すると復習から外れる。
    static let intervals = [3, 7]
    static let sessionSize = 10

    private(set) var items: [Item] = []

    init() {}

    init(data: Data) {
        self = (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    var nextDue: Date? { items.map(\.due).min() }

    func dueIDs(at date: Date = .now) -> [String] {
        items.filter { $0.due <= date }.sorted { $0.due < $1.due }.map(\.id)
    }

    /// 通常のスプリントの結果。正解しても、待っている復習はそのまま残す。
    mutating func recordPractice(_ id: String, correct: Bool, at date: Date = .now) {
        if !correct { schedule(id, step: 0, from: date) }
    }

    mutating func recordReview(_ id: String, correct: Bool, at date: Date = .now) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        schedule(id, step: correct ? item.step + 1 : 0, from: date)
    }

    private mutating func schedule(_ id: String, step: Int, from date: Date) {
        items.removeAll { $0.id == id }
        guard Self.intervals.indices.contains(step) else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let due = calendar.date(byAdding: .day, value: Self.intervals[step], to: today) ?? today
        items.append(Item(id: id, step: step, due: due))
    }
}

struct StarterReadingAssessmentHistory: Codable {
    struct Result: Codable, Identifiable {
        let formID: String
        let completedAt: Date
        let scores: [Int: Int]

        var id: String { formID }

        func score(for stage: StarterSprint.Stage) -> Int { scores[stage.rawValue, default: 0] }

        var suggestedStage: StarterSprint.Stage {
            let stages = StarterReadingAssessment.stages
            if stages.allSatisfy({ score(for: $0) == StarterReadingAssessment.questionsPerStage }) {
                return .thoughts
            }
            return stages.min { (score(for: $0), $0.rawValue) < (score(for: $1), $1.rawValue) } ?? .svo
        }

        func change(for stage: StarterSprint.Stage, from previous: Self?) -> Int? {
            previous.map { score(for: stage) - $0.score(for: stage) }
        }
    }

    struct Attempt: Codable {
        let formID: String
        private(set) var answers: [Int] = []
        private(set) var chunkIndex = 0

        func question(in form: StarterReadingAssessment) -> StarterReadingAssessment.Item? {
            guard formID == form.id, form.items.indices.contains(answers.count) else { return nil }
            return form.items[answers.count]
        }

        func chunk(in form: StarterReadingAssessment) -> String? {
            guard let question = question(in: form), question.chunks.indices.contains(chunkIndex) else { return nil }
            return question.chunks[chunkIndex]
        }

        mutating func advance(in form: StarterReadingAssessment) {
            guard chunk(in: form) != nil else { return }
            chunkIndex += 1
        }

        mutating func answer(_ choice: Int, questionID: String, in form: StarterReadingAssessment) {
            guard let question = question(in: form), question.id == questionID,
                  chunkIndex == question.chunks.count, question.check.choices.indices.contains(choice) else { return }
            answers.append(choice)
            chunkIndex = 0
        }
    }

    private(set) var active: Attempt?
    private(set) var results: [Result] = []

    func nextForm(in forms: [StarterReadingAssessment]) -> StarterReadingAssessment? {
        guard active == nil else { return nil }
        let completed = Set(results.map(\.formID))
        return forms.first { !completed.contains($0.id) }
    }

    mutating func start(in forms: [StarterReadingAssessment]) {
        guard let form = nextForm(in: forms) else { return }
        active = Attempt(formID: form.id)
    }

    mutating func advance(in form: StarterReadingAssessment) {
        active?.advance(in: form)
    }

    mutating func answer(_ choice: Int, questionID: String, in form: StarterReadingAssessment, at date: Date = .now) {
        guard var attempt = active, attempt.formID == form.id else { return }
        attempt.answer(choice, questionID: questionID, in: form)
        if attempt.answers.count == form.items.count {
            let scores = zip(form.items, attempt.answers).reduce(into: [Int: Int]()) { scores, pair in
                let (item, answer) = pair
                scores[item.stage.rawValue, default: 0] += answer == item.check.answer ? 1 : 0
            }
            results.append(Result(formID: form.id, completedAt: date, scores: scores))
            active = nil
        } else {
            active = attempt
        }
    }
}
