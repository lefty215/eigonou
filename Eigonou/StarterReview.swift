import SwiftUI

enum StarterReviewQuestion: Identifiable {
    case reading(StarterSprint.Question, StarterTopic)
    case writing(StarterWritingQuestion)

    var id: String {
        switch self {
        case .reading(let question, _): question.id
        case .writing(let question): question.id
        }
    }

    static func all(sprints: [StarterSprint], writing: [StarterWritingQuestion]) -> [StarterReviewQuestion] {
        sprints.flatMap { sprint in sprint.questions.map { .reading($0, sprint.topic) } } + writing.map { .writing($0) }
    }
}

extension StarterReviewQueue {
    static func dayText(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().locale(Locale(identifier: "ja_JP")))
    }
}

/// 「今日の学習」と学習記録、レベルに数える。保存できなくても練習は続ける。
@MainActor
func saveStarterAttempt(_ id: String, mode: TrainingMode, correct: Bool) {
    let attempt = StarterAttempt(questionID: id, mode: mode, isCorrect: correct)
    try? TrainingHistoryRepository().save(attempt)
    LevelTracker.shared.add(attempt)
}

/// スプリントの結果画面で、間違えた問題がいつ復習に出るかを知らせる。
struct StarterReviewNotice: View {
    let mistakes: Int

    var body: some View {
        if mistakes > 0 {
            Text("間違えた\(mistakes)問は、\(StarterReviewQueue.intervals[0])日後に「間違えた問題の復習」に出ます。")
                .font(.subheadline)
        }
    }
}

/// 復習日が来た問題を、ReadingとWritingを合わせて出題する。
struct StarterReviewView: View {
    @AppStorage(StarterReviewQueue.storageKey) private var reviewData = Data()
    @State private var questions: [StarterReviewQuestion] = []
    @State private var results: [Bool] = []

    let available: [StarterReviewQuestion]
    var today: TodayStepAction? = nil
    let onDone: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if questions.indices.contains(results.count) {
                        let nextTitle = results.count + 1 == questions.count ? "結果を見る" : "次の問題へ"
                        let progress = "\(results.count + 1) / \(questions.count) 問"
                        switch questions[results.count] {
                        case let .reading(question, topic):
                            StarterReadingReview(question: question, topic: topic, progress: progress, nextTitle: nextTitle,
                                                 onAnswer: { record(question.id, mode: .reading, correct: $0) },
                                                 onNext: { results.append($0) })
                                .id(question.id)
                        case .writing(let question):
                            StarterWritingReview(question: question, progress: progress, nextTitle: nextTitle) { correct in
                                record(question.id, mode: .writing, correct: correct)
                                results.append(correct)
                            }
                            .id(question.id)
                        }
                    } else if !questions.isEmpty {
                        result
                    } else {
                        Text("今日復習する問題はありません。")
                        StudyButton(today?.nextTitle ?? "スターターに戻る", highlighted: true, action: onDone)
                    }
                }
                .id("review-top")
                .frame(maxWidth: 560)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: results.count) {
                proxy.scrollTo("review-top", anchor: .top)
                if results.count == questions.count { today?.onDone() }
            }
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle("間違えた問題の復習")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { if questions.isEmpty { start() } }
    }

    private var result: some View {
        let mistakes = results.filter { !$0 }.count
        let remaining = dueQuestions.count
        return VStack(alignment: .leading, spacing: 14) {
            Label("復習完了", systemImage: "checkmark.circle.fill")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("\(results.count - mistakes) / \(questions.count)問正解")
                .font(.title2.monospacedDigit())
            if mistakes > 0 {
                Text("間違えた\(mistakes)問は、\(StarterReviewQueue.intervals[0])日後にもう一度出ます。")
            }
            if let today {
                StudyButton(today.nextTitle, highlighted: true, action: onDone)
            }
            if remaining > 0 {
                StudyButton("残りの\(remaining)問も復習する", highlighted: today == nil, action: start)
            }
            if today == nil {
                StudyButton("スターターに戻る", highlighted: remaining == 0, action: onDone)
            }
            ResultAd()
        }
    }

    private var dueQuestions: [StarterReviewQuestion] {
        let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return StarterReviewQueue(data: reviewData).dueIDs().compactMap { byID[$0] }
    }

    private func start() {
        questions = Array(dueQuestions.prefix(today == nil ? StarterReviewQueue.sessionSize : TodayPlan.reviewLimit))
        results = []
    }

    private func record(_ id: String, mode: TrainingMode, correct: Bool) {
        saveStarterAttempt(id, mode: mode, correct: correct)
        var queue = StarterReviewQueue(data: reviewData)
        queue.recordReview(id, correct: correct)
        reviewData = queue.data
    }
}

private struct StarterReadingReview: View {
    @State private var session: StarterSprintSession
    let progress: String
    let nextTitle: String
    let onAnswer: (Bool) -> Void
    let onNext: (Bool) -> Void

    init(question: StarterSprint.Question, topic: StarterTopic, progress: String, nextTitle: String,
         onAnswer: @escaping (Bool) -> Void, onNext: @escaping (Bool) -> Void) {
        var session = StarterSprintSession(sprint: StarterSprint(id: question.id, stage: nil, topic: topic, title: "",
                                                                questions: [question]))
        session.start()
        _session = State(initialValue: session)
        self.progress = progress
        self.nextTitle = nextTitle
        self.onAnswer = onAnswer
        self.onNext = onNext
    }

    var body: some View {
        StarterReadingQuestionView(session: $session, progress: progress, nextTitle: nextTitle) {
            onNext(session.score == 1)
        }
        .onChange(of: session.phase) {
            if session.phase == .feedback { onAnswer(session.score == 1) }
        }
    }
}

private struct StarterWritingReview: View {
    @State private var explanation: Sentence?
    let question: StarterWritingQuestion
    let progress: String
    let nextTitle: String
    let onNext: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(progress)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            WritingExercise(sentence: question.sentence, nextTitle: nextTitle, isStarter: true,
                            showsTranslation: question.showsJapanese,
                            onExplain: { explanation = question.sentence }) { onNext($0.firstFinalCorrect) }
        }
        .sheet(item: $explanation) { sentence in
            StarterWritingExplanation(sentence: sentence, topic: question.topic) { explanation = nil }
        }
    }
}
