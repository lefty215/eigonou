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

    mutating func showExplanation() {
        guard phase == .judging else { return }
        phase = .explanation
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
        let original = sentence.text.split(whereSeparator: \.isWhitespace).enumerated().map {
            Word(id: $0.offset, text: Self.trimPunctuation(String($0.element)))
        }
        let expected = original.map { $0.text.lowercased() }
        let expectedWords = expected.sorted()
        let alternatives = (sentence.acceptedAnswers ?? []).map {
            $0.split(whereSeparator: \.isWhitespace).map { Self.trimPunctuation(String($0)).lowercased() }
        }.filter { $0.sorted() == expectedWords }
        answers = [expected] + alternatives
        attempt = WritingAttempt(sentenceID: sentence.id, wordCount: original.count)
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

    private static func trimPunctuation(_ word: String) -> String {
        let trimmed = word.trimmingCharacters(in: .punctuationCharacters)
        return trimmed.isEmpty ? word : trimmed
    }
}
