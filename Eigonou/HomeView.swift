import StoreKit
import SwiftUI

/// 起動画面。続き・今日の学習・各タブへの入口をまとめる。
struct HomeView: View {
    let repository: ContentRepository
    let sprints: [StarterSprint]
    let writing: [StarterWritingQuestion]
    @Binding var path: [Destination]
    let onHome: () -> Void
    let onStarter: () -> Void
    let onTraining: () -> Void
    let onBook: (String?) -> Void
    let onIntro: () -> Void
    @AppStorage("lessonID") private var lastLessonID: String?
    @AppStorage("lastSeriesID") private var lastSeriesID: String?
    @AppStorage("completedLessonID") private var completedLessonID: String?
    @AppStorage("lastPracticeMode") private var lastPracticeMode: TrainingMode = .reading
    @AppStorage(TodayPlan.storageKey) private var planData = Data()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @State private var today: DailyTrainingHistory.Day?
    @State private var readingStage: StarterSprint.Stage?
    @State private var writingStage: StarterSprint.Stage?
    @State private var reviewCount = 0
    @State private var showingSettings = false
    @State private var showingNotices = false
    @State private var opensIntro = false

    enum Destination: Hashable {
        case practice(lessonID: String, seriesID: String?, mode: TrainingMode)
        case standalone
        case analytics
        case today
    }

    private var lastLesson: Lesson? { lastLessonID.flatMap { repository.lesson(id: $0) } }
    private var lastSeries: LessonSeries? {
        repository.series(id: lastSeriesID).flatMap { $0.lessonIDs.contains(lastLessonID ?? "") ? $0 : nil }
    }
    private var resumeLesson: Lesson? {
        guard let lastLesson, lastLesson.id == completedLessonID, let lastSeries else { return lastLesson }
        return repository.lessons(in: lastSeries)
            .drop(while: { $0.id != lastLesson.id }).dropFirst().first ?? lastLesson
    }
    private var newestSeries: [LessonSeries] {
        Array(SeriesSortOrder.newest.sorted(repository.series, in: repository).prefix(6))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 8) {
                        Text("英語脳")
                            .font(.largeTitle.weight(.heavy))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        HeaderButton(label: NoticeCenter.shared.hasUnread ? "お知らせ、未読あり" : "お知らせ", icon: "bell") {
                            showingNotices = true
                        }
                        .overlay(alignment: .topTrailing) {
                            if NoticeCenter.shared.hasUnread {
                                Circle()
                                    .fill(.red)
                                    .frame(width: 12, height: 12)
                                    .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        HeaderButton(label: "設定", icon: "gearshape") { showingSettings = true }
                    }
                    todayPlanCard
                    VStack(alignment: .leading, spacing: 8) {
                        levelCards
                        GuideNote(levels: LevelTracker.shared.levels)
                    }
                    quickTraining
                    todayCard
                    practiceCards
                    newBooks
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .background(paper.ignoresSafeArea())
            .onAppear(perform: reload)
            .task { await askForReview() }
            .onChange(of: scenePhase) { if scenePhase == .active { reload() } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case let .practice(id, seriesID, mode):
                    StudyView(repository: repository, initialLesson: repository.lesson(id: id),
                              series: repository.series(id: seriesID), mode: mode, onHome: onHome)
                case .standalone:
                    StudyView(repository: repository, onHome: onHome)
                case .today:
                    TodayView(repository: repository, sprints: sprints, writing: writing, onHome: onHome)
                case .analytics:
                    AnalyticsView(repository: repository)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(.visible, for: .navigationBar)
                }
            }
        }
        .sheet(isPresented: $showingSettings, onDismiss: {
            // 設定が閉じ終わってから、案内に切り替える。
            guard opensIntro else { return }
            opensIntro = false
            onIntro()
        }) { settingsSheet }
        .sheet(isPresented: $showingNotices) { NoticeListView() }
        .foregroundStyle(ink)
        .tint(ink)
    }

    /// 復習、スターター、読み物を順に進める入口。
    private var todayPlanCard: some View {
        let _ = scenePhase
        let plan = TodayPlan(data: planData)
        let remaining = plan.remaining(hasReview: reviewCount > 0)
        let steps = remaining.map { step in
            step == .review ? "復習\(min(reviewCount, TodayPlan.reviewLimit))問" : step.title
        }
        return Button {
            path.append(.today)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: plan.isFinished ? "checkmark" : "play.fill")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.18), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.isFinished ? "今日の10分 完了" : "今日の10分").font(.title3.bold())
                    Text(plan.isFinished ? "もう一度やる" : (plan.done.isEmpty ? "" : "残り：") + steps.joined(separator: " → "))
                        .font(.subheadline)
                }
                Spacer()
                chevron
            }
            .padding(14)
            .foregroundStyle(.white)
            .background(board, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    /// 読む・書くの今のレベル。
    @ViewBuilder
    private var levelCards: some View {
        if let readingLevel = LevelTracker.shared.levels[.reading], let writingLevel = LevelTracker.shared.levels[.writing] {
            Button { path.append(.analytics) } label: {
                HStack(alignment: .top, spacing: 12) {
                    levelCard(readingLevel, mode: .reading)
                    levelCard(writingLevel, mode: .writing)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
        }
    }

    private func levelCard(_ level: PracticeLevel, mode: TrainingMode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(mode.label).font(.subheadline)
            Text("\(LevelProgress.label(level.current))レベル")
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            ProgressView(value: level.progress).tint(mode.barColor)
            Group {
                if level.correctCount == 0 {
                    Text("\(mode == .reading ? "読めた" : "正解した")\(PracticeLevel.sourceLabel(level.current))はまだ0文")
                } else {
                    Text((level.answeredCount < PracticeLevel.windowSize ? "\(level.answeredCount)文" : "直近\(PracticeLevel.windowSize)文")
                         + "のうち\(level.correctCount)文\(mode == .reading ? "読めた" : "正解")")
                }
                if let next = level.next {
                    Text("\(PracticeLevel.promotionCount)文で\(LevelProgress.label(next))レベルへ")
                }
                if level.highest > level.current {
                    Text("これまでの最高：\(LevelProgress.label(level.highest))レベル")
                }
            }
            .font(.caption)
            .foregroundStyle(ink.opacity(0.75))
            Spacer(minLength: 0)
        }
        .homeCard()
    }

    private var quickTraining: some View {
        Button {
            if let lesson = resumeLesson {
                open(lesson, in: lastSeries, mode: lastPracticeMode)
            } else if let series = repository.series.first, let lesson = repository.lessons(in: series).first {
                open(lesson, in: series, mode: .reading)
            } else {
                path.append(.standalone)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(sky, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(lastLesson == nil ? "すぐ練習" : "続きから")
                        .font(.headline)
                    if let resumeLesson {
                        Text(resumeLesson.title)
                            .font(.subheadline)
                    }
                }
                Spacer()
                chevron
            }
            .homeCard()
        }
        .buttonStyle(.plain)
    }

    private var todayCard: some View {
        Button {
            path.append(.analytics)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("今日の学習").font(.headline)
                    Spacer()
                    Text("学習記録").font(.subheadline)
                    chevron
                }
                if let today {
                    HStack(alignment: .top, spacing: 8) {
                        todayValue(today.readingSentences, unit: "文", label: "読む")
                        todayValue(today.writing.count, unit: "問", label: "書く")
                        todayValue(today.subject.count, unit: "問", label: "主語")
                        todayValue(today.starter.count, unit: "問", label: "スターター")
                    }
                } else {
                    Text("学習記録を読み込めませんでした。").font(.subheadline)
                }
            }
            .homeCard()
        }
        .buttonStyle(.plain)
    }

    private func todayValue(_ value: Int, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(value)").font(.title2.bold())
                Text(unit).font(.caption)
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(ink.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var practiceCards: some View {
        VStack(spacing: 12) {
            entryCard("スターター", icon: "flag", color: lemon, action: onStarter) {
                if readingStage == nil && writingStage == nil {
                    Text("すべてのステージをクリアしました")
                } else {
                    Text("読む：\(readingStage?.titleText ?? Text("クリア済み"))")
                    Text("書く：\(writingStage?.titleText ?? Text("クリア済み"))")
                }
                if reviewCount > 0 { Text("間違えた問題の復習：\(reviewCount)問") }
            }
            entryCard("トレーニング", icon: "dumbbell", color: mint, action: onTraining) {
                Text("主語、動詞、句の練習")
            }
        }
    }

    private func entryCard<Detail: View>(_ title: String, icon: String, color: Color, action: @escaping () -> Void,
                                         @ViewBuilder detail: () -> Detail) -> some View {
        let detail = detail()
        return Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(color, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    detail
                        .font(.subheadline)
                        .foregroundStyle(ink.opacity(0.8))
                }
                Spacer()
                chevron
            }
            .homeCard()
        }
        .buttonStyle(.plain)
    }

    private var newBooks: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("新着のブック")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { onBook(nil) } label: {
                    Text("すべて見る")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(newestSeries) { series in
                        Button { onBook(series.id) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                SeriesCover(asset: series.cover, height: 100, level: repository.levelLabel(of: series))
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                Text(series.title)
                                    .font(.subheadline.weight(.bold))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(width: 160, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .accessibilityHidden(true)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                LabeledContent("自動で読む", value: "単語数に応じる（最低2秒）")
                Button("はじめの案内を見る") {
                    opensIntro = true
                    showingSettings = false
                }
                if PromotionGuide.isAvailable { GuideSettingsSection() }
                Link("プライバシーポリシー", destination: URL(string: "https://eigonou.iteletta.jp/privacy.html")!)
                if AdminSession.isOffered { AdminLoginSection() }
                Section("基本語彙の出典") {
                    Link("New General Service List 1.2",
                         destination: URL(string: "https://www.newgeneralservicelist.com/new-general-service-list")!)
                    Text("Charles Browne, Brent Culligan, Joseph Phillips")
                        .font(.footnote)
                    Link("CC BY-SA 4.0",
                         destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                }
            }
            .navigationTitle("設定")
            .toolbar { Button("閉じる") { showingSettings = false } }
        }
    }

    private func reload() {
        let history = TrainingHistoryRepository()
        LevelTracker.shared.load(sentences: repository.lessons.flatMap(repository.sentences(in:)), sprints: sprints, writing: writing)
        PromotionGuide.shared.sync()
        Task { await NoticeCenter.shared.refresh() }
        if let lessons = try? history.load().attempts,
           let writing = try? history.loadWriting().attempts,
           let subject = try? history.loadSubject().attempts,
           let starter = try? history.loadStarter().attempts {
            today = DailyTrainingHistory(lessons: lessons, writing: writing, subject: subject, starter: starter,
                                         period: .week).days.last
        } else {
            today = nil
        }
        let defaults = UserDefaults.standard
        reviewCount = StarterReviewQueue(data: defaults.data(forKey: StarterReviewQueue.storageKey) ?? Data()).dueIDs().count
        readingStage = StarterSprint.Stage.allCases.first { !defaults.bool(forKey: $0.readingClearedKey) }
        writingStage = StarterSprint.Stage.allCases.first { !defaults.bool(forKey: $0.writingClearedKey) }
    }

    /// ホームが落ち着いてから頼む。別の画面へ移ると取り消され、次にホームへ戻ったときにやり直す。
    private func askForReview() async {
        guard ReviewRequest.shared.isPending else { return }
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, path.isEmpty, !showingSettings, !showingNotices, LevelTracker.shared.change == nil,
              UIApplication.shared.applicationState == .active, ReviewRequest.shared.take() else { return }
        requestReview()
    }

    private func open(_ lesson: Lesson, in series: LessonSeries?, mode: TrainingMode) {
        path.append(.practice(lessonID: lesson.id, seriesID: series?.id, mode: mode))
    }
}

/// 公式からのお知らせの一覧。ホームのベルから開く。
private struct NoticeListView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let notices = NoticeCenter.shared.notices
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if notices.isEmpty {
                        Text("お知らせは、まだありません。")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    }
                    ForEach(notices) { notice in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(notice.dateLabel)
                                .font(.caption)
                                .foregroundStyle(ink.opacity(0.75))
                            Text(notice.title).font(.headline)
                            Text(notice.body)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            if let link = notice.link {
                                Link(destination: link) {
                                    Label("くわしく読む", systemImage: "arrow.up.right")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                            }
                        }
                        .homeCard()
                    }
                    feedback
                        .padding(.top, 12)
                }
                .frame(maxWidth: 680)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle("お知らせ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("閉じる") { dismiss() } }
        }
        .foregroundStyle(ink)
        .tint(ink)
        // 開いている間に届いた分も、見たことにする。
        .onChange(of: notices, initial: true) { NoticeCenter.shared.markAllSeen() }
    }

    /// ご意見の入口。メールアプリが使えない端末でも送れるよう、宛先も文字で出す。
    private var feedback: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ご意見・ご要望").font(.headline)
            Text("気づいたことや、困ったことをお送りください。").font(.subheadline)
            Link(destination: Self.feedbackURL) {
                Label("メールで送る", systemImage: "envelope")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            Text("宛先：\(Self.feedbackAddress)")
                .font(.footnote)
                .foregroundStyle(ink.opacity(0.75))
                .textSelection(.enabled)
        }
        .homeCard()
    }

    private static let feedbackAddress = "support@iteletta.jp"
    private static let feedbackURL: URL = {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = feedbackAddress
        parts.queryItems = [URLQueryItem(name: "subject", value: "英語脳へのご意見")]
        return parts.url!
    }()
}

struct HeaderButton: View {
    let label: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(muted, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private extension View {
    func homeCard() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(muted) }
            .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}
