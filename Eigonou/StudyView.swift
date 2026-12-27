import SwiftUI
import NaturalLanguage
import UIKit

let paper = Color.white
/// 枠線と、選んでいないものの地。
let muted = Color(red: 0.910, green: 0.910, blue: 0.929)
let ink = Color(red: 0.169, green: 0.169, blue: 0.212)
/// 黒板の色。アイコンと、画面で一番目立たせるところだけに使う。
let board = Color(red: 0.137, green: 0.318, blue: 0.247)
/// 次へ進むボタンと「書く」。
let mint = Color(red: 0.784, green: 0.918, blue: 0.831)
/// 選んでいるものと「読む」。
let sky = Color(red: 0.769, green: 0.890, blue: 0.965)
let lemon = Color(red: 0.984, green: 0.914, blue: 0.627)
let pink = Color(red: 0.976, green: 0.827, blue: 0.871)
/// 白地に置く棒は、薄い色だと見えにくいので濃くする。
let skyBar = Color(red: 0.549, green: 0.776, blue: 0.918)
let mintBar = Color(red: 0.561, green: 0.816, blue: 0.647)
/// 英文の中で、今出た部分や足した部分を示す文字と線。
let accentText = Color(red: 0.690, green: 0.278, blue: 0.416)

/// 白い画面に置くカードの地。枠線がないと背景に溶ける。
struct CardSurface: View {
    var fill = Color.white
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(fill)
            .overlay { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(muted) }
    }
}

extension TrainingMode {
    var color: Color { self == .writing ? mint : sky }
    var barColor: Color { self == .writing ? mintBar : skyBar }
}

struct StudyView: View {
    @Environment(AdminSession.self) private var admin
    let repository: ContentRepository
    private let history = TrainingHistoryRepository()
    let mode: TrainingMode
    @AppStorage("readingStage") private var stage: ReadingStage = .cumulative
    @State private var lessonID: String?
    @AppStorage("lessonID") private var lastLessonID: String?
    @AppStorage("lastPracticeMode") private var lastPracticeMode: TrainingMode = .reading
    @AppStorage("lastSeriesID") private var lastSeriesID: String?
    @AppStorage("completedLessonID") private var completedLessonID: String?
    @AppStorage("favoriteLessonIDs") private var storedFavorites = Data()
    @State private var sentenceIndex = 0
    @State private var readingStartChunk: Int?
    @State private var previousReadingSentence: Sentence?
    @State private var exercise = UUID()
    @State private var showingCompletion = false
    @State private var completionSaveFailed = false
    @State private var showsResultAd = false
    @State private var explanation: Sentence?
    @State private var correction: Sentence?
    @State private var completedReadingStages: Set<ReadingStage> = []
    @State private var highestReadingLevel = 0
    /// 今の文の記録。「もう一度」や「解説を見る」を押したあと、次の文へ進むまで持っておく。
    @State private var readingAttempt: ReadingAttempt?
    let series: LessonSeries?
    let category: Category?
    let today: TodayStepAction?
    let onHome: () -> Void

    private var matchingLessons: [Lesson] {
        if let series { return repository.lessons(in: series) }
        if let category { return repository.lessons(matching: category) }
        return repository.lessons
    }
    private var lessonIndex: Int? { matchingLessons.firstIndex { $0.id == lessonID } }
    private var lesson: Lesson? { lessonID.flatMap { repository.lesson(id: $0) } }
    /// ブックから開いたレッスンだけを数える。トレーニングではシリーズがない。
    private var isLocked: Bool { series != nil && lessonID.map(LessonAccess.shared.isLocked) == true }
    private var nextLesson: Lesson? { lessonIndex.flatMap { matchingLessons[safe: $0 + 1] } }
    private var nextTitle: String { today?.nextTitle ?? "次のレッスン" }
    private var onNext: (() -> Void)? { today?.onNext ?? nextLesson.map { next in { openLesson(next.id) } } }
    private var favoriteLessonIDs: Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: storedFavorites)) ?? []
    }

    private var sentences: [Sentence] {
        if let lesson { return repository.sentences(in: lesson) }
        return repository.standaloneSentences(for: category)
    }

    init(repository: ContentRepository, initialLesson: Lesson? = nil, series: LessonSeries? = nil,
         category: Category? = nil, mode: TrainingMode = .reading,
         today: TodayStepAction? = nil, onHome: @escaping () -> Void) {
        self.repository = repository
        self.series = series
        self.category = category
        self.mode = mode
        self.today = today
        self.onHome = onHome
        _lessonID = State(initialValue: initialLesson?.id)
    }

    var body: some View {
        ScrollViewReader { proxy in
            studyScrollView {
                proxy.scrollTo("lesson-review", anchor: .top)
            }
            .onChange(of: lesson?.id) {
                proxy.scrollTo("study-top", anchor: .top)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onHome) {
                    Label("ホームに戻る", systemImage: "house")
                        .labelStyle(.iconOnly)
                }
            }
            if admin.isAdmin, mode == .reading, !showingCompletion,
               lesson != nil, let sentence = sentences[safe: sentenceIndex] {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        correction = sentence
                    } label: {
                        Label("教材を修正", systemImage: "pencil")
                            .labelStyle(.iconOnly)
                    }
                }
            }
        }
        .sheet(item: $correction) { sentence in
            if let lesson { AdminCorrectionSheet(lesson: lesson, sentence: sentence) }
        }
    }

    private func studyScrollView(onReview: @escaping () -> Void) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let lesson {
                    lessonHeader(lesson).id("study-top")
                }
                if isLocked, let lesson {
                    LockedLessonView(lessonID: lesson.id, onUnlock: rememberLesson)
                        .id(lesson.id)
                } else if showingCompletion, let lesson {
                    if lesson.questions.isEmpty {
                        LessonReadingResult(
                            title: mode == .reading ? "読了" : "練習完了",
                            sentences: sentences,
                            vocabulary: repository.basicVocabulary,
                            source: repository.source(for: lesson),
                            isFavorite: favoriteLessonIDs.contains(lesson.id),
                            onToggleFavorite: { toggleFavorite(lesson.id) },
                            restartTitle: mode == .reading ? "もう一度読む" : "もう一度書く",
                            onRestart: restart,
                            nextTitle: nextTitle, onNextLesson: onNext,
                            retrySave: completionSaveFailed ? { recordCompletion(lesson) } : nil
                        )
                        .id("lesson-review")
                        .onAppear(perform: onReview)
                    } else {
                        LessonQuiz(
                            questions: lesson.questions,
                            sentences: sentences,
                            vocabulary: repository.basicVocabulary,
                            source: repository.source(for: lesson),
                            isFavorite: favoriteLessonIDs.contains(lesson.id),
                            onToggleFavorite: { toggleFavorite(lesson.id) },
                            restartTitle: mode == .reading ? "もう一度読む" : "もう一度書く",
                            onRestart: restart,
                            nextTitle: nextTitle, onNextLesson: onNext,
                            onReview: onReview,
                            onRecord: { result, feedback in
                                try recordTraining(lesson: lesson, result: result, feedback: feedback)
                            }
                        )
                        .id(exercise)
                    }
                } else if let sentence = sentences[safe: sentenceIndex] {
                    Group {
                        switch mode {
                        case .reading:
                            ReadingExercise(
                                sentence: sentence,
                                stage: stage,
                                after: previousReadingSentence,
                                startingAtChunk: readingStartChunk,
                                skipSharedPrefix: lesson == nil,
                                paused: explanation != nil || correction != nil || LevelTracker.shared.change != nil
                            ) { response in
                                respond(response, to: sentence)
                            } header: { level in
                                readingHeader(level: level, chunkCount: sentence.chunks.count)
                            }
                        case .writing:
                            VStack(spacing: 14) {
                                HStack {
                                    lessonPosition
                                    Spacer()
                                    writingLevelPicker(currentLevel: sentence.level)
                                }
                                .font(.subheadline.weight(.semibold))
                            WritingExercise(sentence: sentence, nextTitle: writingNextTitle,
                                                onExplain: { explanation = sentence },
                                                onFirstFinalCheck: { LevelTracker.shared.add(LevelProgress.answers(writing: [$0]), mode: .writing) }) { _ in advance() }
                            }
                        }
                    }
                    .id(exercise)
                } else {
                    ContentUnavailableView(
                        "該当する練習問題がありません",
                        systemImage: "text.magnifyingglass"
                    )
                }
                if let previousReadingSentence, mode == .reading, !showingCompletion {
                    StudyButton("前の文の解説") { explanation = previousReadingSentence }
                }
                if showingCompletion, showsResultAd, !isLocked {
                    ResultAd().id(exercise)
                }
            }
            .frame(maxWidth: 560)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onAppear { rememberLesson() }
        .sheet(item: $explanation) { sentence in
            NavigationStack {
                ScrollView {
                    SentenceExplanation(sentence: sentence)
                        .padding(20)
                }
                .navigationTitle("解説")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("閉じる") { explanation = nil }
                    }
                }
            }
        }
    }

    private func lessonHeader(_ lesson: Lesson) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let series {
                Text(series.title).font(.caption.weight(.semibold))
            }
            if let lessonIndex {
                Text("レッスン \(lessonIndex + 1)").font(.caption)
            }
            Text(lesson.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(mode.color, in: RoundedRectangle(cornerRadius: 12))
    }

    private var writingNextTitle: String {
        guard let lesson, sentenceIndex == sentences.count - 1 else { return "次へ" }
        return lesson.questions.isEmpty ? "練習を終える" : "確認テストへ"
    }

    private func readingHeader(level: Int, chunkCount: Int) -> some View {
        HStack {
            Menu {
                ForEach(ReadingStage.allCases) { item in
                    Button(item.label) {
                        guard stage != item else { return }
                        stage = item
                        showSentence(at: sentenceIndex, startingAtChunk: level - 1)
                    }
                }
            } label: {
                Label(stage.label, systemImage: "chevron.down")
                    .frame(minHeight: 44)
            }
            .tint(ink)
            Spacer()
            lessonPosition
            if lesson != nil { Spacer() }
            Menu {
                Picker("チャンク", selection: Binding(
                    get: { level },
                    set: { newLevel in
                        guard level != newLevel else { return }
                        showSentence(at: sentenceIndex, startingAtChunk: newLevel - 1)
                    }
                )) {
                    ForEach(1...chunkCount, id: \.self) { item in
                        Text("チャンク\(item)").tag(item)
                    }
                }
            } label: {
                Label("チャンク\(level)", systemImage: "chevron.down")
                    .frame(minHeight: 44)
            }
            .tint(ink)
        }
        .font(.subheadline.weight(.semibold))
    }

    @ViewBuilder
    private var lessonPosition: some View {
        if lesson != nil {
            Text("\(sentenceIndex + 1) / \(sentences.count)")
                .monospacedDigit()
        }
    }

    private func writingLevelPicker(currentLevel: Int) -> some View {
        Menu {
            Picker("レベル", selection: Binding(
                get: { currentLevel },
                set: { level in
                    guard currentLevel != level,
                          let index = sentences.firstIndex(where: { $0.level == level }) else { return }
                    showSentence(at: index)
                }
            )) {
                ForEach(Set(sentences.map(\.level)).sorted(), id: \.self) { level in
                    Text("レベル\(level)").tag(level)
                }
            }
        } label: {
            Label("レベル\(currentLevel)", systemImage: "chevron.down")
                .frame(minHeight: 44)
        }
        .tint(ink)
    }

    private func toggleFavorite(_ id: String) {
        var ids = favoriteLessonIDs
        if ids.remove(id) == nil {
            ids.insert(id)
        }
        if let data = try? JSONEncoder().encode(ids) {
            storedFavorites = data
        }
    }

    private func openLesson(_ id: String) {
        guard lessonID != id else { return }
        lessonID = id
        rememberLesson()
        restart()
    }

    private func rememberLesson() {
        guard let lessonID else { return }
        if series != nil, !LessonAccess.shared.open(lessonID) { return }
        lastLessonID = lessonID
        lastSeriesID = series?.id
        lastPracticeMode = mode
    }

    private func restart() {
        resetReadingConditions()
        showSentence(at: 0)
    }

    private func resetReadingConditions() {
        completedReadingStages = []
        highestReadingLevel = 0
        readingAttempt = nil
    }

    private func respond(_ response: ReadingAttempt.Response, to sentence: Sentence) {
        var attempt = readingAttempt ?? ReadingAttempt(sentence: sentence, response: response)
        let isFirst = readingAttempt == nil
        if !isFirst { attempt.record(response) }
        try? history.save(attempt)
        if isFirst { LevelTracker.shared.add(LevelProgress.answers(reading: [attempt]), mode: .reading) }
        switch response {
        case .again, .explained:
            readingAttempt = attempt
        case .understood, .skipped:
            readingAttempt = nil
            advance(levelUp: true)
        }
    }

    private func recordTraining(lesson: Lesson, result: QuizResult?, feedback: DifficultyFeedback?) throws {
        let items = repository.sentences(in: lesson)
        let reading: TrainingAttempt.ReadingConditions? = mode == .reading ? .init(
            stages: ReadingStage.allCases.filter { completedReadingStages.contains($0) },
            highestChunkLevel: highestReadingLevel,
            automaticPace: completedReadingStages.contains(.timed) ? .standard : nil
        ) : nil
        try history.save(TrainingAttempt(
            id: exercise,
            lessonID: lesson.id,
            mode: mode,
            sentenceCount: items.count,
            chunkCount: items.reduce(0) { $0 + $1.chunks.count },
            highestSyntaxDifficulty: items.map(\.level).max() ?? 1,
            reading: reading,
            quiz: result,
            finishedAt: result == nil ? .now : nil,
            feedback: feedback
        ))
        if result == nil || feedback != nil {
            completedLessonID = lesson.id
            showsResultAd = true
        }
        today?.onDone()
    }

    private func recordCompletion(_ lesson: Lesson) {
        do {
            try recordTraining(lesson: lesson, result: nil, feedback: nil)
            completionSaveFailed = false
        } catch {
            completionSaveFailed = true
        }
    }

    private func showSentence(at index: Int, startingAtChunk: Int? = nil) {
        sentenceIndex = index
        readingStartChunk = startingAtChunk
        previousReadingSentence = nil
        showingCompletion = false
        completionSaveFailed = false
        showsResultAd = false
        exercise = UUID()
    }

    private func advance(levelUp: Bool = false) {
        let items = sentences
        guard let current = items[safe: sentenceIndex] else { return }
        readingStartChunk = nil
        previousReadingSentence = levelUp ? current : nil
        if let lesson {
            if levelUp {
                completedReadingStages.insert(stage)
                highestReadingLevel = max(highestReadingLevel, current.chunks.count)
            }
            if sentenceIndex == items.count - 1 {
                exercise = UUID()
                if lesson.questions.isEmpty { recordCompletion(lesson) }
                showingCompletion = true
                return
            } else {
                sentenceIndex += 1
            }
        } else if levelUp {
            if let higher = items.firstIndex(where: { $0.level > current.level }) {
                sentenceIndex = higher
            } else if let firstAtLevel = items.firstIndex(where: { $0.level == current.level }) {
                let next = sentenceIndex + 1
                sentenceIndex = items[safe: next]?.level == current.level ? next : firstAtLevel
            }
        } else {
            sentenceIndex = (sentenceIndex + 1) % items.count
        }
        exercise = UUID()
    }
}

private struct ReadingExercise<Header: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: ReadingSession
    let paused: Bool
    let onRespond: (ReadingAttempt.Response) -> Void
    let header: (Int) -> Header

    init(sentence: Sentence, stage: ReadingStage, after previous: Sentence?, startingAtChunk: Int?,
         skipSharedPrefix: Bool, paused: Bool, onRespond: @escaping (ReadingAttempt.Response) -> Void,
         @ViewBuilder header: @escaping (Int) -> Header) {
        _session = State(initialValue: ReadingSession(sentence: sentence, stage: stage, after: previous,
                                                      startingAtChunk: startingAtChunk, skipSharedPrefix: skipSharedPrefix))
        self.paused = paused
        self.onRespond = onRespond
        self.header = header
    }

    private func readAgain() {
        onRespond(.again)
        session = ReadingSession(sentence: session.sentence, stage: session.stage)
    }

    private var isTimerRunning: Bool {
        !paused && scenePhase == .active && session.stage == .timed && session.phase == .reading
    }

    var body: some View {
        VStack(spacing: 14) {
            header(session.level)
            Group {
                switch session.phase {
                case .ready:
                    Text("英文をチャンクごとに自動表示します。")
                        .font(.title3)
                case .reading, .judging:
                    if session.visibleChunks.isEmpty {
                        Text("英文の意味をつかめましたか？")
                            .font(.title3)
                    } else {
                        ReadingWords(chunks: session.visibleChunks, firstNewWordIndex: session.firstNewWordIndex)
                    }
                case .explanation:
                    SentenceExplanation(sentence: session.sentence)
                }
            }
            .studyCard(alignment: .topLeading)

            switch session.phase {
            case .ready:
                StudyButton("はじめる", highlighted: true) { session.startTimedReading() }
            case .reading:
                if session.stage != .timed {
                    StudyButton("次へ", highlighted: true) {
                        session.advance(automatically: false)
                    }
                }
            case .judging:
                VStack(spacing: 8) {
                    StudyButton("分かった", highlighted: true) { onRespond(.understood) }
                    StudyButton("もう一度", highlighted: true, tint: lemon, action: readAgain)
                    StudyButton("分からないけど進む", highlighted: true, tint: pink) { onRespond(.skipped) }
                    Button("解説を見る") {
                        onRespond(.explained)
                        session.showExplanation()
                    }
                    .font(.footnote)
                    .foregroundStyle(ink.opacity(0.72))
                    .frame(minHeight: 44)
                }
            case .explanation:
                VStack(spacing: 8) {
                    StudyButton("もう一度", highlighted: true, tint: lemon, action: readAgain)
                    StudyButton("進む") { onRespond(.skipped) }
                }
            }
        }
        .task(id: isTimerRunning) {
            guard isTimerRunning else { return }
            while session.phase == .reading {
                do {
                    try await Task.sleep(for: .seconds(session.automaticDisplaySeconds))
                    try Task.checkCancellation()
                } catch {
                    return
                }
                guard isTimerRunning else { return }
                session.advance(automatically: true)
            }
        }
    }
}

private struct ReadingWords: View {
    let chunks: [String]
    let firstNewWordIndex: Int?
    @ScaledMetric(relativeTo: .title) private var wordSpacing = 7.0
    @ScaledMetric(relativeTo: .title) private var lineSpacing = 5.0

    var body: some View {
        let words = chunks.flatMap { $0.split(whereSeparator: \.isWhitespace) }
        WordRow(horizontalSpacing: wordSpacing, verticalSpacing: lineSpacing) {
            ForEach(words.indices, id: \.self) { index in
                Text(String(words[index]))
                    .underline(index >= (firstNewWordIndex ?? words.count), color: accentText)
                    .font(.title.weight(.semibold))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(chunks.joined(separator: " ")))
    }
}

/// レベルが上がった、または下がったことを知らせる。
struct LevelChangeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var askingForGuide = false
    let change: PracticeLevel.Change
    let mode: TrainingMode
    let onDone: () -> Void

    var body: some View {
        Group {
            if askingForGuide { GuideConsentView(onDone: onDone) } else { message }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .presentationDetents([.medium])
    }

    private var message: some View {
        let source = PracticeLevel.sourceLabel(change.sourceID)
        let current = LevelProgress.label(change.level.current)
        return VStack(spacing: 14) {
            Spacer()
            VStack(spacing: 10) {
                if change.isPromotion {
                    Text("昇格！").font(.title2.bold()).foregroundStyle(.green)
                    Text("\(current)レベル").font(.system(size: 44, weight: .heavy))
                    Text("\(source)\(mode == .reading ? "を\(change.correctCount)文読めました" : "に\(change.correctCount)文正解しました")。")
                } else {
                    Text("\(current)レベルで固め直そう").font(.title.bold())
                    Text("\(source)が、直近\(PracticeLevel.windowSize)文のうち\(change.correctCount)文になりました。"
                         + (change.level.next.map { "\(PracticeLevel.promotionCount)文\(mode == .reading ? "読めたら" : "正解したら")、\(LevelProgress.label($0))レベルに戻ります。" } ?? ""))
                    Text("これまでの最高：\(LevelProgress.label(change.level.highest))レベル").font(.subheadline)
                }
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .scaleEffect(shown || reduceMotion ? 1 : 0.6)
            Spacer()
            StudyButton("続ける", highlighted: true) {
                if change.isPromotion, PromotionGuide.shared.shouldAsk { askingForGuide = true } else { onDone() }
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.45)) { shown = true } }
    }
}

struct WritingExercise: View {
    @State private var session: WritingSession
    @State private var saveFailed = false
    private let history = TrainingHistoryRepository()
    let nextTitle: String
    let isStarter: Bool
    let showsTranslation: Bool
    let onExplain: () -> Void
    let onFirstFinalCheck: (WritingAttempt) -> Void
    let onNext: (WritingAttempt) -> Void

    init(sentence: Sentence, nextTitle: String, isStarter: Bool = false, showsTranslation: Bool = true,
         onExplain: @escaping () -> Void, onFirstFinalCheck: @escaping (WritingAttempt) -> Void = { _ in },
         onNext: @escaping (WritingAttempt) -> Void) {
        _session = State(initialValue: WritingSession(sentence: sentence))
        self.nextTitle = nextTitle
        self.isStarter = isStarter
        self.showsTranslation = showsTranslation
        self.onExplain = onExplain
        self.onFirstFinalCheck = onFirstFinalCheck
        self.onNext = onNext
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsTranslation || session.attempt.isSolved {
                Text(session.sentence.translation)
                    .font(.title2.weight(.semibold))
                    .studyCard()
            } else {
                Text("単語だけを見て、英文を作ってください。")
                    .foregroundStyle(.secondary)
            }
            WordRow {
                ForEach(Array(session.selected.enumerated()), id: \.element.id) { index, word in
                    chip(word, position: index + 1) { session.remove(word) }
                        .contextMenu {
                            if !session.attempt.isSolved {
                                if index > 0 {
                                    Button("前へ移動", systemImage: "arrow.left") { session.move(word, by: -1) }
                                }
                                if index + 1 < session.selected.count {
                                    Button("後ろへ移動", systemImage: "arrow.right") { session.move(word, by: 1) }
                                }
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(8)
            .background(CardSurface(cornerRadius: 12))
            .accessibilityLabel("解答欄")

            WordRow {
                ForEach(session.available) { word in
                    chip(word) { session.select(word) }
                }
            }

            if let feedback = session.feedback {
                Group {
                    if let position = feedback.check.firstMistakePosition {
                        Text("\(position)語目から語順を見直してください。")
                    } else {
                        Text(feedback.isFinal ? "正解！" : "ここまで正しい語順です。")
                    }
                }
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.updatesFrequently)
            }

            if session.attempt.isSolved {
                StudyButton(nextTitle, highlighted: true) { onNext(session.attempt) }
            } else {
                HStack {
                    StudyButton("やり直す") { session.reset() }
                        .disabled(session.selected.isEmpty)
                    StudyButton("答え合わせ", highlighted: true) {
                        session.check()
                        if !isStarter { saveAttempt() }
                        if session.feedback?.isFinal == true, session.attempt.finalCheckCount == 1 {
                            onFirstFinalCheck(session.attempt)
                        }
                    }
                        .disabled(!session.canCheck)
                }
            }
            if session.feedback?.isFinal == true || (isStarter && session.attempt.finalCheckCount > 0) {
                StudyButton("解説を見る", action: onExplain)
            }
            if isStarter && !session.attempt.isSolved && session.attempt.finalCheckCount > 0 {
                StudyButton(nextTitle) { onNext(session.attempt) }
            }
            if saveFailed {
                Text("学習記録を保存できませんでした。")
                    .font(.footnote)
                Button("もう一度保存", action: saveAttempt)
            }
        }
    }

    private func chip(_ word: WritingSession.Word, position: Int? = nil, action: @escaping () -> Void) -> some View {
        let selected = position != nil
        let mark = position.flatMap { position -> Bool? in
            guard let feedback = session.feedback else { return nil }
            guard let mistake = feedback.check.firstMistakePosition else { return true }
            return position <= mistake ? position < mistake : nil
        }
        let background = mark.map { $0 ? Color.green.opacity(0.28) : Color.red.opacity(0.28) }
            ?? (selected ? sky : muted)
        return Button(action: action) {
            Text(word.text)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(background, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(session.attempt.isSolved)
        .accessibilityValue(mark.map { $0 ? "語順が正しい" : "最初に誤った単語" } ?? "")
        .accessibilityHint(selected ? "単語を戻す" : "解答に追加する")
    }

    private func saveAttempt() {
        do {
            try history.save(session.attempt)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}

private struct SentenceExplanation: View {
    let sentence: Sentence
    var englishText: AttributedString? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(englishText ?? AttributedString(sentence.text)).font(.title3.weight(.semibold))
            Text(sentence.translation)
            if !sentence.explanation.isEmpty { Text(sentence.explanation) }
            if let vocabulary = sentence.vocabulary, !vocabulary.isEmpty {
                Divider()
                ForEach(vocabulary) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.term).font(.headline)
                        Text(entry.meaning)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReadingDictionaryText {
    private static let commonForms = [
        "am": "be", "are": "be", "is": "be", "was": "be", "were": "be", "been": "be",
        "has": "have", "had": "have", "does": "do", "did": "do", "done": "do",
        "me": "i", "my": "i", "him": "he", "his": "he", "her": "she", "its": "it",
        "us": "we", "our": "we", "them": "they", "their": "they",
    ]

    private static func isBasic(_ word: String, lemma: String, vocabulary: Set<String>) -> Bool {
        if vocabulary.contains(word) || vocabulary.contains(lemma) { return true }
        if let base = commonForms[word] { return vocabulary.contains(base) }
        // Some devices do not have English lemma data available.
        guard word == lemma, word.count > 3 else { return false }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), vocabulary.contains(String(word.dropLast())) {
            return true
        }
        if word.hasSuffix("ing") {
            let stem = String(word.dropLast(3))
            return vocabulary.contains(stem) || vocabulary.contains(stem + "e")
        }
        return false
    }

    static func make(_ english: String, vocabulary: Set<String>) -> AttributedString {
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = english
        let bounds = english.startIndex..<english.endIndex
        tagger.setLanguage(.english, range: bounds)
        var text = AttributedString()
        var start = english.startIndex
        tagger.enumerateTags(in: bounds, unit: .word, scheme: .lemma,
                             options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
            text.append(AttributedString(String(english[start..<range.lowerBound])))
            let word = String(english[range])
            let lemma = tag?.rawValue.lowercased() ?? word.lowercased()
            var token = AttributedString(word)
            if word.unicodeScalars.contains(where: CharacterSet.letters.contains),
               !isBasic(word.lowercased(), lemma: lemma, vocabulary: vocabulary) {
                var lookup = URLComponents()
                lookup.scheme = "eigonou-dictionary"
                lookup.queryItems = [URLQueryItem(name: "word", value: word),
                                     URLQueryItem(name: "lemma", value: lemma)]
                token.link = lookup.url
                token.underlineStyle = .single
            }
            text.append(token)
            start = range.upperBound
            return true
        }
        text.append(AttributedString(String(english[start...])))
        return text
    }
}

private struct ReadingDictionary: ViewModifier {
    private struct Lookup: Identifiable {
        let term: String
        var id: String { term }
    }

    @State private var lookup: Lookup?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "eigonou-dictionary" else { return .systemAction }
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                guard let word = items?.first(where: { $0.name == "word" })?.value else { return .discarded }
                let lemma = items?.first(where: { $0.name == "lemma" })?.value ?? word
                let term = UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: word) ? word : lemma
                lookup = Lookup(term: term)
                return .handled
            })
            .sheet(item: $lookup) { lookup in
                DictionaryDefinition(term: lookup.term)
            }
    }
}

private struct DictionaryDefinition: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}

private struct LessonReadingResult: View {
    let title: String
    let sentences: [Sentence]
    let vocabulary: Set<String>
    let source: LessonSource?
    let isFavorite: Bool
    let onToggleFavorite: () -> Void
    let restartTitle: String
    let onRestart: () -> Void
    let nextTitle: String
    let onNextLesson: (() -> Void)?
    let retrySave: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            LessonReviewButton(sentences: sentences, vocabulary: vocabulary)
            if let retrySave {
                Text("学習履歴を保存できませんでした。").font(.footnote)
                StudyButton("保存をやり直す", action: retrySave)
            }
            if let onNextLesson { StudyButton(nextTitle, highlighted: true, action: onNextLesson) }
            StudyButton(restartTitle, highlighted: onNextLesson == nil, action: onRestart)
            StudyButton(isFavorite ? "お気に入りから外す" : "お気に入りに追加",
                        systemImage: isFavorite ? "bookmark.fill" : "bookmark", action: onToggleFavorite)
            if let source {
                Divider().padding(.vertical, 6)
                LessonSourceCredit(source: source)
            }
        }
        .padding(18)
        .background(CardSurface(cornerRadius: 16))
    }
}

private struct LessonReviewButton: View {
    let sentences: [Sentence]
    let vocabulary: Set<String>
    @State private var showingReview = false

    var body: some View {
        Button {
            showingReview = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "book")
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("英文・日本語訳を見る").font(.headline)
                    Text("読んだ内容を確認する")
                        .font(.subheadline)
                        .foregroundStyle(ink.opacity(0.72))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(muted) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("英文・日本語訳を見る")
        .sheet(isPresented: $showingReview) {
            NavigationStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        Text("下線のある英単語をタップして辞書で調べられます。")
                            .font(.footnote)
                        ForEach(sentences) { sentence in
                            SentenceExplanation(sentence: sentence, englishText: ReadingDictionaryText.make(
                                sentence.text, vocabulary: vocabulary
                            ))
                            .padding(14)
                            .background(CardSurface(cornerRadius: 12))
                        }
                    }
                    .frame(maxWidth: 560)
                    .padding(18)
                    .frame(maxWidth: .infinity)
                }
                .background(paper.ignoresSafeArea())
                .foregroundStyle(ink)
                .tint(ink)
                .navigationTitle("英文・日本語訳")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("閉じる") { showingReview = false }
                    }
                }
                .modifier(ReadingDictionary())
            }
        }
    }
}

private struct LessonSourceCredit: View {
    let source: LessonSource

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Link(source.creditTitle, destination: source.url)
            DisclosureGroup("出典・ライセンス詳細") {
                VStack(alignment: .leading, spacing: 8) {
                    if !source.section.isEmpty { Text(source.section) }
                    if let license = source.license, let licenseURL = source.licenseURL {
                        Link("教材用に再構成 · \(license)", destination: licenseURL)
                    }
                    ForEach(source.references ?? []) { reference in
                        Link(reference.title, destination: reference.url)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
        }
        .font(.footnote)
        .tint(ink)
    }
}

private struct LessonQuiz: View {
    let questions: [Question]
    let sentences: [Sentence]
    let vocabulary: Set<String>
    let source: LessonSource?
    let isFavorite: Bool
    let onToggleFavorite: () -> Void
    let restartTitle: String
    let onRestart: () -> Void
    let nextTitle: String
    let onNextLesson: (() -> Void)?
    let onReview: () -> Void
    let onRecord: (QuizResult, DifficultyFeedback?) throws -> Void
    @State private var index = 0
    @State private var selectedChoice: Int?
    @State private var correctCount = 0
    @State private var result: QuizResult?
    @State private var feeling: PerceivedDifficulty?
    @State private var reasons: Set<DifficultyAxis> = []
    @State private var quizWasEasy = false
    @State private var feedbackSaved = false
    @State private var saveFailed = false

    var body: some View {
        let question = questions[index]
        VStack(alignment: .leading, spacing: 12) {
            Text("確認テスト").font(.title2.weight(.bold))
            Text(question.question).font(.headline)
            ForEach(question.choices.indices, id: \.self) { choice in
                StudyButton(question.choices[choice], highlighted: selectedChoice == choice, tint: sky) {
                    answer(choice, for: question)
                }
                .allowsHitTesting(selectedChoice == nil)
            }
            if let selectedChoice {
                Text(selectedChoice == question.correctAnswer ? "正解！" : "正解は「\(question.choices[question.correctAnswer])」です。")
                    .font(.headline)
                Text(question.explanation)
                if let result {
                    Text("\(result.correctCount) / \(result.questionCount) 問正解")
                        .font(.headline)
                    if feedbackSaved {
                        LessonReviewButton(sentences: sentences, vocabulary: vocabulary).id("lesson-review")
                        if let onNextLesson {
                            StudyButton(nextTitle, highlighted: true, action: onNextLesson)
                        }
                        StudyButton(restartTitle, highlighted: onNextLesson == nil, action: onRestart)
                        StudyButton(isFavorite ? "お気に入りから外す" : "お気に入りに追加",
                                    systemImage: isFavorite ? "bookmark.fill" : "bookmark", action: onToggleFavorite)
                        if let source {
                            Divider().padding(.vertical, 6)
                            LessonSourceCredit(source: source)
                        }
                    } else {
                        if let source { LessonSourceCredit(source: source) }
                        feedbackForm
                    }
                } else {
                    StudyButton("次の問題", highlighted: true) {
                        index += 1
                        self.selectedChoice = nil
                    }
                }
            }
        }
        .padding(18)
        .background(CardSurface(cornerRadius: 16))
        .onChange(of: feedbackSaved) { _, saved in
            if saved { onReview() }
        }
    }

    @ViewBuilder
    private var feedbackForm: some View {
        Divider()
        if let feeling, feeling != .justRight {
            Text(feeling == .tooHard ? "どこが難しかったですか？" : "どこが簡単でしたか？")
                .font(.headline)
            Text("当てはまるものを選べます（複数可）")
                .font(.subheadline)
            ForEach(DifficultyAxis.allCases, id: \.self) { axis in
                let selected = reasons.contains(axis)
                StudyButton(axis.label(for: feeling), highlighted: selected, tint: sky) {
                    if selected {
                        reasons.remove(axis)
                    } else {
                        reasons.insert(axis)
                    }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if feeling == .tooEasy {
                StudyButton("確認テストの問題が簡単だった", highlighted: quizWasEasy, tint: sky) {
                    quizWasEasy.toggle()
                }
                .accessibilityAddTraits(quizWasEasy ? .isSelected : [])
            }
            StudyButton("続ける", highlighted: true) { saveFeedback(feeling) }
            Button("回答を選び直す") {
                self.feeling = nil
                reasons = []
                quizWasEasy = false
            }
            .frame(minHeight: 44)
        } else {
            Text("どうでしたか？").font(.headline)
            ForEach(PerceivedDifficulty.allCases, id: \.self) { choice in
                StudyButton(choice.label) {
                    if choice == .justRight {
                        saveFeedback(choice)
                    } else {
                        feeling = choice
                    }
                }
            }
        }
        if saveFailed {
            Text("学習履歴を保存できませんでした。もう一度お試しください。")
                .font(.footnote)
        }
    }

    private func answer(_ choice: Int, for question: Question) {
        guard selectedChoice == nil else { return }
        selectedChoice = choice
        if choice == question.correctAnswer { correctCount += 1 }
        if index == questions.count - 1 {
            let finalResult = QuizResult(correctCount: correctCount, questionCount: questions.count, completedAt: .now)
            result = finalResult
            persist(finalResult, feedback: nil)
        }
    }

    private func saveFeedback(_ feeling: PerceivedDifficulty) {
        guard let result else { return }
        let feedback = DifficultyFeedback(
            feeling: feeling,
            reasons: DifficultyAxis.allCases.filter { reasons.contains($0) },
            quizWasEasy: feeling == .tooEasy ? quizWasEasy : nil
        )
        persist(result, feedback: feedback)
        feedbackSaved = !saveFailed
    }

    private func persist(_ result: QuizResult, feedback: DifficultyFeedback?) {
        do {
            try onRecord(result, feedback)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}

struct StudyButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let highlighted: Bool
    let tint: Color
    let systemImage: String?
    let action: () -> Void

    init(_ title: String, highlighted: Bool = false, tint: Color = mint, systemImage: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.highlighted = highlighted
        self.tint = tint
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) }
                else { Text(title) }
            }
                .font(.body.weight(.semibold))
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(highlighted ? tint : .white, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(muted) }
                .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
    }
}

private struct WordRow: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        positions(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(width: bounds.width, subviews: subviews)
        for (view, frame) in zip(subviews, layout.frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func positions(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        var frames: [CGRect] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), frames)
    }
}

private extension View {
    func studyCard(alignment: Alignment = .leading) -> some View {
        frame(maxWidth: .infinity, minHeight: 150, alignment: alignment)
            .padding(20)
            .background(CardSurface(cornerRadius: 16))
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
