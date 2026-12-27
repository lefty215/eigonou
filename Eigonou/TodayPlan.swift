import SwiftUI

/// ホームの「今日の10分」。復習、スターター1スプリント、読み物1本を順に進めた記録。日付が変わると最初に戻る。
struct TodayPlan: Codable, Equatable {
    enum Step: String, Codable, CaseIterable {
        case review, starter, book

        var title: String {
            switch self {
            case .review: "復習"
            case .starter: "スターター"
            case .book: "読み物"
            }
        }
    }

    static let storageKey = "todayPlan"
    /// 1日に出す復習の上限（仮）。
    static let reviewLimit = 5

    private(set) var day: Date
    private(set) var done: [Step] = []

    init(at date: Date = .now) {
        day = Calendar.current.startOfDay(for: date)
    }

    /// 別の日の記録は使わない。
    init(data: Data, at date: Date = .now) {
        if let saved = try? JSONDecoder().decode(Self.self, from: data),
           Calendar.current.isDate(saved.day, inSameDayAs: date) {
            self = saved
        } else {
            self.init(at: date)
        }
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    var isFinished: Bool { done.contains(.starter) && done.contains(.book) }

    mutating func complete(_ step: Step) {
        if !done.contains(step) { done.append(step) }
    }

    /// 復習する問題がない日は、復習を飛ばす。
    func remaining(hasReview: Bool) -> [Step] {
        guard !isFinished else { return [] }
        return Step.allCases.filter { !done.contains($0) && ($0 != .review || hasReview) }
    }
}

/// 練習画面を「今日の10分」の一部として開くときの、結果画面のボタンと記録。
struct TodayStepAction {
    let nextTitle: String
    let onDone: () -> Void
    let onNext: () -> Void
}

enum TodaySprint {
    case reading(StarterSprint)
    case writing([StarterWritingQuestion], StarterSprint.Stage, number: Int)

    /// 次に進むStageのReading、全StageをクリアしていればWritingから、最後に解いてから最も時間がたったスプリントを選ぶ。
    static func next(sprints: [StarterSprint], writing: [StarterWritingQuestion], attempts: [StarterAttempt],
                     readingCleared: (StarterSprint.Stage) -> Bool,
                     writingCleared: (StarterSprint.Stage) -> Bool) -> TodaySprint? {
        let answered = attempts.reduce(into: [String: Date]()) {
            $0[$1.questionID] = max($0[$1.questionID] ?? .distantPast, $1.answeredAt)
        }
        // 途中でやめたスプリントをもう一度出せるように、最後の問題を解いた日時で比べる。
        func lastPlayed(_ id: String?) -> Date { id.flatMap { answered[$0] } ?? .distantPast }

        let stages = StarterSprint.Stage.allCases
        if stages.allSatisfy(readingCleared), let stage = stages.first(where: { !writingCleared($0) }) {
            let questions = writing.filter { $0.stage == stage }
            let size = StarterSprint.questionCount
            let groups = (0..<questions.count / size).map { Array(questions[$0 * size..<($0 + 1) * size]) }
            if let index = groups.indices.min(by: { lastPlayed(groups[$0].last?.id) < lastPlayed(groups[$1].last?.id) }) {
                return .writing(groups[index], stage, number: index + 1)
            }
        }
        let current = stages.first { !readingCleared($0) }
        return sprints.filter { current == nil ? $0.stage != nil : $0.stage == current }
            .min { lastPlayed($0.questions.last?.id) < lastPlayed($1.questions.last?.id) }
            .map { .reading($0) }
    }
}

extension ContentRepository {
    /// 読みかけのレッスン、同じシリーズの次の未クリア、ほかのシリーズの未クリアの順に選ぶ。
    func todayLesson(lastLessonID: String?, lastSeriesID: String?, cleared: Set<String>) -> (lesson: Lesson, series: LessonSeries?)? {
        let lastSeries = series(id: lastSeriesID).flatMap { $0.lessonIDs.contains(lastLessonID ?? "") ? $0 : nil }
        let lastLesson = lastLessonID.flatMap { lesson(id: $0) }
        if let lastLesson, !cleared.contains(lastLesson.id) { return (lastLesson, lastSeries) }
        if let lastSeries {
            let items = lessons(in: lastSeries)
            let later = items.drop { $0.id != lastLessonID }
            if let next = (later + items).first(where: { !cleared.contains($0.id) }) { return (next, lastSeries) }
        }
        let recommended = series.filter { $0.id == "travel-english" }
        for item in recommended + series {
            if let next = lessons(in: item).first(where: { !cleared.contains($0.id) }) { return (next, item) }
        }
        return lastLesson.map { ($0, lastSeries) }
    }
}

struct TodayView: View {
    let repository: ContentRepository
    let sprints: [StarterSprint]
    let writing: [StarterWritingQuestion]
    let onHome: () -> Void
    @AppStorage(TodayPlan.storageKey) private var planData = Data()
    /// 開いたときに決めた残りの項目。練習の途中で変わらないように、画面の状態として持つ。
    @State private var steps: [TodayPlan.Step] = []
    @State private var position = 0
    @State private var sprint: TodaySprint?
    @State private var lesson: (lesson: Lesson, series: LessonSeries?)?
    @State private var started = false

    private var current: TodayPlan.Step? { steps.indices.contains(position) ? steps[position] : nil }

    var body: some View {
        VStack(spacing: 0) {
            if let current {
                progress(current)
                content(current).id(current)
            } else if started {
                finished
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { if !started { start() } }
    }

    private func progress(_ current: TodayPlan.Step) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.element) { index, step in
                HStack(spacing: 4) {
                    if index < position { Image(systemName: "checkmark").accessibilityHidden(true) }
                    Text(step.title)
                }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(step == current ? mint : muted, in: Capsule())
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今日の10分　\(steps.count)つのうち\(position + 1)つ目、\(current.title)")
    }

    @ViewBuilder
    private func content(_ step: TodayPlan.Step) -> some View {
        let action = action(for: step)
        switch step {
        case .review:
            StarterReviewView(available: StarterReviewQuestion.all(sprints: sprints, writing: writing),
                              today: action, onDone: action.onNext)
        case .starter:
            switch sprint {
            case .reading(let sprint):
                StarterSprintView(sprint: sprint, today: action,
                                  onClear: {
                                      if let stage = sprint.stage {
                                          UserDefaults.standard.set(true, forKey: stage.readingClearedKey)
                                      }
                                  },
                                  onContinue: nil, onNextStage: nil)
            case let .writing(questions, stage, number):
                StarterWritingSprintView(questions: questions, number: number, today: action,
                                         onClear: { UserDefaults.standard.set(true, forKey: stage.writingClearedKey) },
                                         onContinue: nil, onNextStage: nil)
            case nil:
                unavailable("スターターの問題を読み込めませんでした", action: action)
            }
        case .book:
            if let lesson {
                StudyView(repository: repository, initialLesson: lesson.lesson, series: lesson.series,
                          mode: .reading, today: action, onHome: onHome)
            } else {
                unavailable("読み物を読み込めませんでした", action: action)
            }
        }
    }

    private func unavailable(_ message: String, action: TodayStepAction) -> some View {
        VStack(spacing: 16) {
            ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
            StudyButton(action.nextTitle, highlighted: true, action: action.onNext)
        }
        .padding(18)
    }

    private var finished: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label("今日の10分 完了", systemImage: "checkmark.circle.fill")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("おつかれさまでした。続きはまた明日出ます。")
                StudyButton("ホームに戻る", highlighted: true, action: onHome)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
    }

    private func action(for step: TodayPlan.Step) -> TodayStepAction {
        let next = steps.indices.contains(position + 1) ? steps[position + 1] : nil
        return TodayStepAction(
            nextTitle: next.map { "次は\($0.title)" } ?? "今日の10分を終える",
            onDone: { complete(step) },
            onNext: {
                complete(step)
                if let index = steps.firstIndex(of: step) { position = index + 1 }
            }
        )
    }

    private func complete(_ step: TodayPlan.Step) {
        var plan = TodayPlan(data: planData)
        plan.complete(step)
        planData = plan.data
    }

    private func start() {
        started = true
        var plan = TodayPlan(data: planData)
        // 終えた日にもう一度押したら、最初から始める。
        if plan.isFinished { plan = TodayPlan() }
        planData = plan.data

        let defaults = UserDefaults.standard
        let history = TrainingHistoryRepository()
        let due = Set(StarterReviewQueue(data: defaults.data(forKey: StarterReviewQueue.storageKey) ?? Data()).dueIDs())
        let hasReview = StarterReviewQuestion.all(sprints: sprints, writing: writing).contains { due.contains($0.id) }
        sprint = TodaySprint.next(sprints: sprints, writing: writing,
                                  attempts: (try? history.loadStarter().attempts) ?? [],
                                  readingCleared: { defaults.bool(forKey: $0.readingClearedKey) },
                                  writingCleared: { defaults.bool(forKey: $0.writingClearedKey) })
        let cleared = (try? history.completedLessonIDsByMode()) ?? [:]
        lesson = repository.todayLesson(lastLessonID: defaults.string(forKey: "lessonID"),
                                        lastSeriesID: defaults.string(forKey: "lastSeriesID"),
                                        cleared: cleared.values.reduce(into: []) { $0.formUnion($1) })
        steps = plan.remaining(hasReview: hasReview)
    }
}

/// StarterView の @AppStorage と同じ保存キー。
extension StarterSprint.Stage {
    var readingClearedKey: String {
        switch self {
        case .svo: "starterSVOStageCleared"
        case .addedInformation: "starterAddedInformationStageCleared"
        case .thoughts: "starterThoughtsStageCleared"
        case .reasons: "starterReasonsStageCleared"
        case .describing: "starterDescribingStageCleared"
        case .purpose: "starterPurposeStageCleared"
        case .longSubject: "starterLongSubjectStageCleared"
        case .combined: "starterCombinedStageCleared"
        }
    }

    var writingClearedKey: String {
        switch self {
        case .svo: "starterSVOWritingCleared"
        case .addedInformation: "starterAddedInformationWritingCleared"
        case .thoughts: "starterThoughtsWritingCleared"
        case .reasons: "starterReasonsWritingCleared"
        case .describing: "starterDescribingWritingCleared"
        case .purpose: "starterPurposeWritingCleared"
        case .longSubject: "starterLongSubjectWritingCleared"
        case .combined: "starterCombinedWritingCleared"
        }
    }
}
