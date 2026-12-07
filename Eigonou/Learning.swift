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

    let sentence: Sentence
    let words: [Word]
    private(set) var selected: [Word] = []
    private(set) var result: Bool?

    init(sentence: Sentence) {
        self.sentence = sentence
        let original = sentence.text.split(whereSeparator: \.isWhitespace).enumerated().map {
            Word(id: $0.offset, text: Self.trimPunctuation(String($0.element)))
        }
        let shuffled = original.shuffled()
        if shuffled == original, original.count > 1 {
            words = Array(shuffled.dropFirst()) + [shuffled[0]]
        } else {
            words = shuffled
        }
    }

    var available: [Word] { words.filter { !selected.contains($0) } }
    var canCheck: Bool { selected.count == words.count && !words.isEmpty }

    mutating func select(_ word: Word) {
        guard available.contains(word), result != true else { return }
        selected.append(word)
        result = nil
    }

    mutating func remove(_ word: Word) {
        guard result != true else { return }
        selected.removeAll { $0.id == word.id }
        result = nil
    }

    mutating func reset() {
        selected.removeAll()
        result = nil
    }

    mutating func check() {
        guard canCheck else { return }
        let answer = selected.map { $0.text.lowercased() }
        result = ([sentence.text] + (sentence.acceptedAnswers ?? [])).contains {
            $0.split(whereSeparator: \.isWhitespace).map { Self.trimPunctuation(String($0)).lowercased() } == answer
        }
    }

    private static func trimPunctuation(_ word: String) -> String {
        let trimmed = word.trimmingCharacters(in: .punctuationCharacters)
        return trimmed.isEmpty ? word : trimmed
    }
}
