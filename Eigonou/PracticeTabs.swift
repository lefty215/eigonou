import Charts
import SwiftUI

struct PracticeModePicker: View {
    @Binding var mode: TrainingMode

    var body: some View {
        Picker("練習方法", selection: $mode) {
            ForEach(TrainingMode.allCases, id: \.self) { item in
                Text(item.label).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }
}

private enum PracticeScope: String, CaseIterable {
    case reading = "読む"
    case writing = "書く"
    case subject = "主語"
    case starter = "スターター"
}

private struct PracticeScopePicker: View {
    @Binding var scope: PracticeScope

    var body: some View {
        Picker("練習方法", selection: $scope) {
            ForEach(PracticeScope.allCases, id: \.self) { item in
                Text(item.rawValue).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }
}

struct LessonPracticeList: View {
    let lessons: [Lesson]
    let completedIDs: [TrainingMode: Set<String>]
    let listMode: TrainingMode
    var isLocked: (String) -> Bool = { _ in false }
    let onOpen: (Lesson, TrainingMode) -> Void

    var body: some View {
        let numbered = Array(lessons.enumerated())
        let cleared = completedIDs[listMode, default: []]
        let completed = numbered.filter { cleared.contains($0.element.id) }
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(numbered.filter { !cleared.contains($0.element.id) }, id: \.element.id) { index, lesson in
                row(lesson, number: index + 1)
            }
            if !completed.isEmpty {
                Text("クリア済み")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
                ForEach(completed, id: \.element.id) { index, lesson in
                    row(lesson, number: index + 1)
                }
            }
        }
    }

    private func row(_ lesson: Lesson, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("レッスン \(number)" + (isLocked(lesson.id) ? "・広告を見ると開けます" : ""))
                .font(.caption)
                .foregroundStyle(ink.opacity(0.75))
            Text(lesson.title).font(.headline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { modeButtons(for: lesson) }
                VStack(alignment: .leading, spacing: 8) { modeButtons(for: lesson) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardSurface(cornerRadius: 12))
    }

    private func modeButtons(for lesson: Lesson) -> some View {
        ForEach(TrainingMode.allCases, id: \.self) { mode in
            let isCleared = completedIDs[mode, default: []].contains(lesson.id)
            Button {
                onOpen(lesson, mode)
            } label: {
                HStack(spacing: 6) {
                    if isCleared {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityHidden(true)
                    }
                    Text(mode.label)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 10)
                .background(mode == listMode ? mode.color : muted, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(lesson.title)、\(mode.label)")
            .accessibilityValue(isCleared ? "クリア済み" : "未クリア")
        }
    }
}

struct TrainingView: View {
    let repository: ContentRepository
    let onHome: () -> Void
    @State private var path = NavigationPath()
    @State private var section: Section = .subject
    @State private var subjectQuestions: [SubjectQuestion] = []
    @State private var subjectPerspectiveQuestions: [SubjectPerspectiveQuestion] = []
    @State private var appendMaterial: AppendMaterial?
    @State private var mode: TrainingMode = .reading
    @State private var verbID: String?
    @State private var completedIDs: [TrainingMode: Set<String>] = [:]

    private enum Section: String, CaseIterable {
        case subject = "主語"
        case verb = "動詞"
        case append = "句"
    }

    private struct Destination: Hashable {
        let mode: TrainingMode
        let verbID: String
        let lessonID: String?
    }

    private var verbs: [Category] { repository.categories.filter { $0.axis == .verb } }

    private var verb: Category? {
        if let selected = verbs.first(where: { $0.id == verbID }) { return selected }
        return verbs.first {
            !repository.lessons(matching: $0).isEmpty || !repository.standaloneSentences(for: $0).isEmpty
        } ?? verbs.first
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Text("トレーニング")
                        .font(.largeTitle.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)
                    Picker("トレーニング", selection: $section) {
                        ForEach(Section.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    if section == .subject {
                        SubjectTrainingMenu(questions: subjectQuestions,
                                            perspectiveQuestionCount: subjectPerspectiveQuestions.count)
                    } else if section == .append {
                        AppendTrainingMenu(isAvailable: appendMaterial != nil)
                    } else {
                        verbPicker
                        PracticeModePicker(mode: $mode)
                        if let verb { lessonChoices(for: verb) }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .background(paper.ignoresSafeArea())
            .onAppear(perform: reloadCompletedLessons)
            .task {
                subjectQuestions = (try? ContentRepository.loadSubjectQuestions()) ?? []
                subjectPerspectiveQuestions = (try? ContentRepository.loadSubjectPerspectiveQuestions()) ?? []
                appendMaterial = try? AppendMaterial.load()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self) { target in
                let category = verbs.first { $0.id == target.verbID }
                let lesson = target.lessonID.flatMap { repository.lesson(id: $0) }
                StudyView(repository: repository, initialLesson: lesson, category: category, mode: target.mode) {
                    path = NavigationPath()
                    onHome()
                }
            }
            .navigationDestination(for: SubjectSelection.self) { selection in
                SubjectPracticeView(questions: subjectQuestions, selection: selection)
            }
            .navigationDestination(for: SubjectPerspectiveFormat.self) { format in
                SubjectPerspectivePracticeView(questions: subjectPerspectiveQuestions, format: format)
            }
            .navigationDestination(for: AppendPractice.self) { practice in
                if let appendMaterial { AppendPracticeView(material: appendMaterial, practice: practice) }
            }
        }
        .foregroundStyle(ink)
    }

    private func reloadCompletedLessons() {
        if let loaded = try? TrainingHistoryRepository().completedLessonIDsByMode() {
            completedIDs = loaded
        }
    }

    private var verbPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(verbs) { item in
                    let selected = verb?.id == item.id
                    Button {
                        verbID = item.id
                    } label: {
                        Text(item.label)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .background(CardSurface(fill: selected ? sky : .white, cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func lessonChoices(for category: Category) -> some View {
        let lessons = repository.lessons(matching: category)
        let sentences = repository.standaloneSentences(for: category)
        if !sentences.isEmpty {
            NavigationLink(value: Destination(mode: mode, verbID: category.id, lessonID: nil)) {
                Label("単文で練習", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(mint, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
        if !lessons.isEmpty {
            Text("レッスン")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LessonPracticeList(lessons: lessons, completedIDs: completedIDs, listMode: mode) { lesson, practiceMode in
                path.append(Destination(mode: practiceMode, verbID: category.id, lessonID: lesson.id))
            }
        }
        if sentences.isEmpty && lessons.isEmpty {
            ContentUnavailableView("該当する教材は準備中です", systemImage: "books.vertical")
        }
    }
}

struct AnalyticsView: View {
    /// 日別グラフ、累計、体感難易度、最近のレッスン。今は隠している。true にすると戻る。
    private static let showsDetails = false

    let repository: ContentRepository
    private let history = TrainingHistoryRepository()
    @State private var levelAnswers: [PracticeScope: [LevelProgress.Answer]] = [:]
    @State private var attempts: [TrainingAttempt] = []
    @State private var writingAttempts: [WritingAttempt] = []
    @State private var unreadableReadingCount = 0
    @State private var subjectAttempts: [SubjectAttempt] = []
    @State private var subjectLoadFailed = false
    @State private var starterAttempts: [StarterAttempt] = []
    @State private var starterLoadFailed = false
    @State private var unreadableStarterCount = 0
    @State private var unreadableSubjectCount = 0
    @State private var unreadableCount = 0
    @State private var unreadableWritingCount = 0
    @State private var loadFailed = false
    @State private var writingLoadFailed = false

    private var unreadableTotal: Int {
        unreadableCount + unreadableReadingCount + unreadableWritingCount + unreadableSubjectCount + unreadableStarterCount
    }
    private var quizResults: [QuizResult] { attempts.compactMap(\.quiz) }
    private var answeredQuestions: Int { quizResults.reduce(0) { $0 + $1.questionCount } }
    private var accuracy: Double {
        guard answeredQuestions > 0 else { return 0 }
        return Double(quizResults.reduce(0) { $0 + $1.correctCount }) / Double(answeredQuestions)
    }
    private var feedback: [DifficultyFeedback] { attempts.compactMap(\.feedback) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                Text("学習記録")
                    .font(.largeTitle.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)

                LevelProgressCard(answers: levelAnswers, onReload: reload)

                if Self.showsDetails { details }
                if unreadableTotal > 0 {
                    Text("\(unreadableTotal)件の記録を読み込めませんでした。")
                        .font(.footnote)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .background(paper.ignoresSafeArea())
        .foregroundStyle(ink)
        .onAppear(perform: reload)
        .refreshable { reload() }
    }

    @ViewBuilder
    private var details: some View {
        DailyAnalyticsCard(lessons: attempts, writing: writingAttempts, subject: subjectAttempts,
                           starter: starterAttempts,
                           readingLoadFailed: loadFailed, writingLoadFailed: writingLoadFailed,
                           subjectLoadFailed: subjectLoadFailed, starterLoadFailed: starterLoadFailed)

        if loadFailed {
            ContentUnavailableView("学習記録を読み込めませんでした", systemImage: "exclamationmark.triangle")
            Button("再読み込み", action: reload)
        } else if attempts.isEmpty && writingAttempts.isEmpty && subjectAttempts.isEmpty
                    && starterAttempts.isEmpty && !writingLoadFailed && !subjectLoadFailed && !starterLoadFailed {
            ContentUnavailableView("学習記録はまだありません", systemImage: "chart.bar",
                                   description: Text("レッスンを終えると、記録がここに表示されます。"))
        } else if !attempts.isEmpty {
            statisticsCard
            if !feedback.isEmpty { difficultyCard }
        }
        if writingLoadFailed {
            Text("書く練習の記録を読み込めませんでした。")
            Button("再読み込み", action: reload)
        } else if !writingAttempts.isEmpty {
            writingCard
        }
        if subjectLoadFailed {
            Text("主語の練習の記録を読み込めませんでした。")
            Button("再読み込み", action: reload)
        } else if unreadableSubjectCount > 0 {
            Text("読み込めなかった主語の練習の記録が\(unreadableSubjectCount)件あります。")
                .font(.footnote)
        }
        if !loadFailed && !attempts.isEmpty {
            Text("最近のレッスン")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(attempts.prefix(10), id: \.id) { attempt in
                VStack(alignment: .leading, spacing: 5) {
                    Text(repository.lesson(id: attempt.lessonID)?.title ?? attempt.lessonID)
                        .font(.subheadline.weight(.bold))
                    if let quiz = attempt.quiz {
                        Text("\(attempt.mode.label)・\(quiz.correctCount)/\(quiz.questionCount)問正解")
                    } else {
                        Text(attempt.mode == .reading ? "読了" : "練習完了")
                    }
                    if let completedAt = attempt.completedAt {
                        Text(completedAt, format: .dateTime.month().day().hour().minute())
                    }
                }
                .font(.subheadline)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CardSurface(cornerRadius: 12))
            }
        }
    }

    private var statisticsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("完了したレッスン", value: "\(Set(attempts.map(\.lessonID)).count)")
            LabeledContent("確認テストの回数", value: "\(quizResults.count)")
            if answeredQuestions > 0 {
                LabeledContent("確認テストの正答率") {
                    Text(accuracy, format: .percent.precision(.fractionLength(0)))
                }
            }
        }
        .padding(15)
        .background(CardSurface(cornerRadius: 14))
    }

    private var difficultyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("体感難易度").font(.headline)
            LabeledContent("簡単すぎた", value: "\(feedback.filter { $0.feeling == .tooEasy }.count)")
            LabeledContent("ちょうど良かった", value: "\(feedback.filter { $0.feeling == .justRight }.count)")
            LabeledContent("難しかった", value: "\(feedback.filter { $0.feeling == .tooHard }.count)")
        }
        .padding(15)
        .background(CardSurface(cornerRadius: 14))
    }

    private var writingCard: some View {
        let stats = WritingStatistics(attempts: writingAttempts)
        let groups = Dictionary(grouping: writingAttempts, by: \.wordCount)
        return VStack(alignment: .leading, spacing: 10) {
            Text("書く").font(.headline).accessibilityAddTraits(.isHeader)
            LabeledContent("最終確認の正答率", value: percent(stats.finalAccuracy))
            LabeledContent("初回完成正答率", value: percent(stats.firstFinalAccuracy))
            LabeledContent("途中確認なしの初回正答率", value: percent(stats.unassistedFirstAccuracy))
            LabeledContent("平均回答時間", value: average(stats.averageCompletionSeconds, unit: "秒"))
            LabeledContent("平均途中確認回数", value: average(stats.averagePartialChecks, unit: "回"))
            DisclosureGroup("語数別の回答時間と途中確認") {
                ForEach(groups.keys.sorted(), id: \.self) { wordCount in
                    let group = WritingStatistics(attempts: groups[wordCount, default: []])
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(wordCount)語・\(group.attempts.count)問").font(.subheadline.weight(.semibold))
                        LabeledContent("平均回答時間", value: average(group.averageCompletionSeconds, unit: "秒"))
                        LabeledContent("平均途中確認回数", value: average(group.averagePartialChecks, unit: "回"))
                    }
                    .padding(.vertical, 5)
                }
            }
        }
        .padding(15)
        .background(CardSurface(cornerRadius: 14))
    }

    private func percent(_ value: Double?) -> String {
        value?.formatted(.percent.precision(.fractionLength(0))) ?? "—"
    }

    private func average(_ value: Double?, unit: String) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(1))) + unit } ?? "—"
    }

    private func reload() {
        do {
            let loaded = try history.load()
            attempts = loaded.attempts
            unreadableCount = loaded.unreadableCount
            loadFailed = false
        } catch {
            loadFailed = true
        }
        do {
            let loaded = try history.loadReading()
            levelAnswers[.reading] = LevelProgress.answers(reading: loaded.attempts)
            unreadableReadingCount = loaded.unreadableCount
        } catch {
            levelAnswers[.reading] = nil
        }
        do {
            let loaded = try history.loadWriting()
            writingAttempts = loaded.attempts
            unreadableWritingCount = loaded.unreadableCount
            writingLoadFailed = false
        } catch {
            writingLoadFailed = true
        }
        do {
            let loaded = try history.loadSubject()
            subjectAttempts = loaded.attempts
            unreadableSubjectCount = loaded.unreadableCount
            subjectLoadFailed = false
        } catch {
            subjectLoadFailed = true
        }
        do {
            let loaded = try history.loadStarter()
            starterAttempts = loaded.attempts
            unreadableStarterCount = loaded.unreadableCount
            starterLoadFailed = false
        } catch {
            starterLoadFailed = true
        }
        levelAnswers[.writing] = writingLoadFailed ? nil : LevelProgress.answers(
            writing: writingAttempts, correctedCounts: LevelProgress.correctedCounts(repository.lessons.flatMap(repository.sentences(in:))))
        levelAnswers[.subject] = subjectLoadFailed ? nil : (try? ContentRepository.loadSubjectQuestions()).map {
            LevelProgress.answers(subject: subjectAttempts, questions: $0)
        }
        if !starterLoadFailed, let sprints = try? ContentRepository.loadStarterSprints().get(),
           let writing = try? ContentRepository.loadStarterWriting().get() {
            levelAnswers[.starter] = LevelProgress.answers(starter: starterAttempts, counts: LevelProgress.starterCounts(sprints: sprints, writing: writing))
        } else {
            levelAnswers[.starter] = nil
        }
    }
}

private struct LevelProgressCard: View {
    /// 読み込めなかったものは入っていない。
    let answers: [PracticeScope: [LevelProgress.Answer]]
    let onReload: () -> Void
    @State private var scope: PracticeScope = .reading
    @State private var chosenUnit: LevelProgress.Unit = .fifty
    @State private var showsVolume = false
    @State private var selectedID: Int?

    /// 50問ごとの学習量はどの棒も同じ高さになるので、日ごとで見せる。
    private var unit: LevelProgress.Unit { showsVolume && chosenUnit == .fifty ? .day : chosenUnit }
    private var rateName: String { scope == .reading ? "読めた率" : "正答率" }
    private var emptyText: String {
        switch scope {
        case .reading: "読む練習で1文ごとに答えると、ここに記録が出ます。"
        case .writing: "書く練習で答え合わせをすると、ここに記録が出ます。"
        case .subject: "主語の練習で答えると、ここに記録が出ます。"
        case .starter: "スターターの問題に答えると、ここに記録が出ます。"
        }
    }

    var body: some View {
        let levels = LevelProgress.levels(from: answers[scope] ?? [], unit: unit)
        let drawn = levels.filter { !$0.points.isEmpty }
        let selected = drawn.first { $0.id == selectedID } ?? drawn.max { $0.count < $1.count }
        VStack(alignment: .leading, spacing: 12) {
            PracticeScopePicker(scope: $scope)
            if let mode: TrainingMode = scope == .reading ? .reading : scope == .writing ? .writing : nil,
               let level = LevelTracker.shared.levels[mode] {
                HStack {
                    Text("今：\(LevelProgress.label(level.current))レベル").font(.headline)
                    Spacer()
                    Text("最高：\(LevelProgress.label(level.highest))レベル").font(.subheadline)
                }
            }
            if answers[scope] == nil {
                Text("学習記録を読み込めませんでした。").font(.subheadline)
                Button("再読み込み", action: onReload)
            } else if levels.isEmpty {
                Text(emptyText).font(.subheadline)
            } else {
                Picker("グラフ", selection: $showsVolume) {
                    Text(rateName).tag(false)
                    Text("学習量").tag(true)
                }
                .pickerStyle(.segmented)
                Text(showsVolume ? "取り組んだ文の数" : "単語数レベルごとの\(rateName)" + (selected.map { "（\($0.points.count > 1 ? "太い線" : "濃い点")：\($0.label)）" } ?? ""))
                    .font(.footnote)
                    .foregroundStyle(ink.opacity(0.72))
                if showsVolume {
                    volumeChart(LevelProgress.volumes(from: answers[scope] ?? [], unit: unit))
                } else {
                    chart(drawn, selected: selected)
                }
                Picker("区切り", selection: Binding(get: { unit }, set: { chosenUnit = $0 })) {
                    ForEach(LevelProgress.Unit.allCases.filter { !showsVolume || $0 != .fifty }) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                // 学習量のグラフはレベルを分けないので、行を選べなくする。
                table(levels, selected: showsVolume ? nil : selected)
                    .allowsHitTesting(!showsVolume)
            }
        }
        .padding(15)
        .background(CardSurface(cornerRadius: 14))
    }

    private func chart(_ levels: [LevelProgress], selected: LevelProgress?) -> some View {
        let slots = unit.slotCount ?? (levels.flatMap(\.points).map(\.slot).max() ?? 0) + 1
        let others = levels.filter { $0.id != selected?.id }
        return VStack(spacing: 4) {
            Chart {
                ForEach(others + [selected].compactMap(\.self)) { level in
                    let isSelected = level.id == selected?.id
                    ForEach(level.points) { point in
                        LineMark(x: .value("区切り", point.slot), y: .value(rateName, point.percent),
                                 series: .value("レベル", level.id))
                            .lineStyle(StrokeStyle(lineWidth: isSelected ? 4 : 2, lineCap: .round, lineJoin: .round))
                            .foregroundStyle(ink.opacity(isSelected ? 1 : 0.25))
                        if isSelected || level.points.count == 1 {
                            PointMark(x: .value("区切り", point.slot), y: .value(rateName, point.percent))
                                .foregroundStyle(ink.opacity(isSelected ? 1 : 0.25))
                        }
                    }
                }
            }
            .chartXScale(domain: 0...max(1, slots - 1), range: .plotDimension(padding: 8))
            .chartYScale(domain: 0...100)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { axis in
                    AxisGridLine()
                    if let value = axis.as(Int.self) { AxisValueLabel { Text("\(value)%") } }
                }
            }
            .frame(height: 180)
            HStack {
                Text(unit == .fifty ? "最初の50問" : unit == .week ? "5週前" : "6日前")
                Spacer()
                if unit != .fifty || slots > 1 {
                    Text(unit == .fifty ? "\(levels.map(\.count).max() ?? 0)問" : unit == .week ? "今週" : "今日")
                }
            }
            .font(.caption)
            .foregroundStyle(ink.opacity(0.72))
            .padding(.leading, 34)
        }
    }

    private func volumeChart(_ volumes: [Int: Int]) -> some View {
        let slots = unit.slotCount ?? 1
        return VStack(spacing: 4) {
            Chart {
                RuleMark(y: .value("文の数", 0)).foregroundStyle(ink.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                ForEach(volumes.sorted { $0.key < $1.key }, id: \.key) { slot, count in
                    BarMark(x: .value("区切り", slot), y: .value("文の数", count), width: .fixed(26))
                        .foregroundStyle(scope == .writing ? mintBar : skyBar)
                        .annotation(position: .top) { Text("\(count)").font(.caption).foregroundStyle(ink) }
                }
            }
            .chartXScale(domain: -0.5...Double(slots) - 0.5)
            .chartYScale(domain: 0...Double(max(1, volumes.values.max() ?? 0)) * 1.15)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 180)
            HStack(spacing: 0) {
                ForEach(0..<slots, id: \.self) { slot in
                    Text(slot == 0 ? (unit == .week ? "5週前" : "6日前") : slot == slots - 1 ? (unit == .week ? "今週" : "今日") : "")
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.caption)
            .foregroundStyle(ink.opacity(0.72))
        }
    }

    private func table(_ levels: [LevelProgress], selected: LevelProgress?) -> some View {
        VStack(spacing: 0) {
            row("レベル", "取り組んだ", rateName)
                .font(.caption)
                .foregroundStyle(ink.opacity(0.72))
            ForEach(levels) { level in
                Divider()
                Button { selectedID = level.id } label: {
                    row(level.label, "\(level.count)文", change(level))
                        .font(.subheadline.weight(level.id == selected?.id ? .bold : .regular))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(level.points.isEmpty)
                .accessibilityAddTraits(level.id == selected?.id ? .isSelected : [])
            }
        }
    }

    private func row(_ level: String, _ count: String, _ change: String) -> some View {
        HStack(spacing: 8) {
            Text(level).frame(width: 76, alignment: .leading)
            Text(count).frame(width: 72, alignment: .leading)
            Text(change).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func change(_ level: LevelProgress) -> String {
        guard let first = level.points.first, let last = level.points.last, first.slot != last.slot else { return "\(level.percent)%" }
        let difference = last.percent - first.percent
        return "\(first.percent)% → \(last.percent)%（\(difference >= 0 ? "+" : "")\(difference)）"
    }
}

private struct DailyAnalyticsCard: View {
    let lessons: [TrainingAttempt]
    let writing: [WritingAttempt]
    let subject: [SubjectAttempt]
    let starter: [StarterAttempt]
    let readingLoadFailed: Bool
    let writingLoadFailed: Bool
    let subjectLoadFailed: Bool
    let starterLoadFailed: Bool
    @State private var period: AnalyticsPeriod = .week
    @State private var scope: PracticeScope = .reading
    @State private var subjectMetric: Metric = .subjectQuestions
    @State private var subjectSelection: SubjectSelection = .mixed
    @State private var starterMetric: Metric = .starterQuestions
    @State private var readingMetric: Metric = .readingSentences
    @State private var writingMetric: Metric = .writingQuestions

    private enum Metric: String, Identifiable {
        case readingLessons = "読了レッスン数"
        case readingSentences = "読了したレッスンの英文数"
        case readingQuizAccuracy = "確認テスト正答率"
        case writingQuestions = "取り組んだ問題数"
        case writingSolved = "完成した英文数"
        case writingWords = "完成した英文の語数"
        case writingFinalAccuracy = "最終確認の正答率"
        case writingFirstAccuracy = "初回完成正答率"
        case writingSeconds = "平均回答時間"
        case writingPartialChecks = "平均途中確認回数"
        case writingUnassistedAccuracy = "途中確認なしの初回正答率"
        case subjectQuestions = "回答した問題数"
        case subjectAccuracy = "主語選択の正答率"
        case subjectSeconds = "主語選択の平均回答時間"
        case subjectMedian = "主語選択の回答時間の中央値"
        case starterQuestions = "スターターで解いた問題数"
        case starterAccuracy = "スターターの正答率"

        var id: Self { self }
        var isVolume: Bool {
            switch self {
            case .readingLessons, .readingSentences, .writingQuestions, .writingSolved, .writingWords, .subjectQuestions,
                 .starterQuestions: true
            default: false
            }
        }
        var isPercentage: Bool {
            self == .readingQuizAccuracy || self == .writingFinalAccuracy || self == .writingFirstAccuracy
                || self == .writingUnassistedAccuracy || self == .subjectAccuracy || self == .starterAccuracy
        }

        func value(for day: DailyTrainingHistory.Day) -> Double? {
            switch self {
            case .readingLessons: Double(day.readingLessons)
            case .readingSentences: Double(day.readingSentences)
            case .readingQuizAccuracy: day.readingQuizAccuracy
            case .writingQuestions: Double(day.writing.count)
            case .writingSolved: Double(day.writing.count(where: \.isSolved))
            case .writingWords: Double(day.writing.reduce(0) { $0 + ($1.isSolved ? $1.wordCount : 0) })
            case .writingFinalAccuracy: day.writingStatistics.finalAccuracy
            case .writingFirstAccuracy: day.writingStatistics.firstFinalAccuracy
            case .writingSeconds: day.writingStatistics.averageCompletionSeconds
            case .writingPartialChecks: day.writingStatistics.averagePartialChecks
            case .writingUnassistedAccuracy: day.writingStatistics.unassistedFirstAccuracy
            case .subjectQuestions: Double(day.subject.count)
            case .subjectAccuracy: day.subjectAccuracy
            case .subjectSeconds: day.subjectAverageSeconds
            case .subjectMedian: day.subjectMedianSeconds
            case .starterQuestions: Double(day.starter.count)
            case .starterAccuracy: day.starterAccuracy
            }
        }

        func format(_ value: Double) -> String {
            if isPercentage { return value.formatted(.percent.precision(.fractionLength(0))) }
            if self == .writingSeconds || self == .subjectSeconds || self == .subjectMedian { return value.formatted(.number.precision(.fractionLength(1))) + "秒" }
            if self == .writingPartialChecks { return value.formatted(.number.precision(.fractionLength(1))) + "回" }
            return value.formatted(.number.precision(.fractionLength(0)))
        }
    }

    private struct Point: Identifiable {
        let date: Date
        let value: Double
        let segment: Int
        var id: Date { date }
    }

    private var metrics: (selection: Binding<Metric>, choices: [Metric], loadFailed: Bool) {
        switch scope {
        case .reading:
            ($readingMetric, [.readingSentences, .readingLessons, .readingQuizAccuracy], readingLoadFailed)
        case .writing:
            ($writingMetric, [.writingQuestions, .writingSolved, .writingWords, .writingFinalAccuracy,
                              .writingFirstAccuracy, .writingSeconds, .writingPartialChecks,
                              .writingUnassistedAccuracy], writingLoadFailed)
        case .subject:
            ($subjectMetric, [.subjectQuestions, .subjectAccuracy, .subjectSeconds, .subjectMedian], subjectLoadFailed)
        case .starter:
            ($starterMetric, [.starterQuestions, .starterAccuracy], starterLoadFailed)
        }
    }

    var body: some View {
        let config = metrics
        let metric = config.selection.wrappedValue
        let calendar = Calendar.current
        let filteredSubject = subjectSelection.kind.map { kind in subject.filter { $0.kind == kind } } ?? subject
        let days = DailyTrainingHistory(lessons: lessons, writing: writing, subject: filteredSubject, starter: starter,
                                        period: period, calendar: calendar).days
        VStack(alignment: .leading, spacing: 12) {
            Text("日別の推移").font(.headline).accessibilityAddTraits(.isHeader)
            PracticeScopePicker(scope: $scope)
            Picker("表示期間", selection: $period) {
                ForEach(AnalyticsPeriod.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if scope == .subject {
                Picker("主語の種類", selection: $subjectSelection) {
                    ForEach(SubjectSelection.allCases) { Text($0.subtitle).tag($0) }
                }
                .pickerStyle(.menu)
                .tint(ink)
            }
            Picker("指標", selection: config.selection) {
                ForEach(config.choices) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)
            .tint(ink)

            if config.loadFailed {
                Text("学習記録を読み込めませんでした。").font(.subheadline)
            } else {
                let points = points(for: metric, days: days)
                if let first = days.first?.date, let last = days.last?.date, !points.isEmpty {
                    let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
                    chart(points: points, metric: metric, range: first...end)
                    if metric.isVolume {
                        LabeledContent("期間の合計", value: metric.format(points.reduce(0) { $0 + $1.value }))
                            .font(.subheadline)
                    }
                } else {
                    Text("この期間は未計測です。").font(.subheadline)
                }
                if scope == .writing && writing.contains(where: { $0.startedAt == nil }) {
                    Text("日時のない過去の記録は累積実績で確認できます。")
                        .font(.footnote)
                        .foregroundStyle(ink.opacity(0.72))
                }
            }
        }
        .padding(15)
        .background(CardSurface(cornerRadius: 14))
    }

    private func points(for metric: Metric, days: [DailyTrainingHistory.Day]) -> [Point] {
        var segment = 0
        return days.compactMap { day in
            guard let value = metric.value(for: day) else {
                segment += 1
                return nil
            }
            return Point(date: day.date, value: value, segment: segment)
        }
    }

    private func chart(points: [Point], metric: Metric, range: ClosedRange<Date>) -> some View {
        Chart(points) { point in
            if metric.isVolume {
                BarMark(x: .value("学習日", point.date, unit: .day), y: .value(metric.rawValue, point.value))
                    .foregroundStyle(skyBar)
            } else {
                LineMark(x: .value("学習日", point.date, unit: .day), y: .value(metric.rawValue, point.value),
                         series: .value("連続区間", point.segment))
                    .foregroundStyle(ink)
                PointMark(x: .value("学習日", point.date, unit: .day), y: .value(metric.rawValue, point.value))
                    .foregroundStyle(ink)
            }
        }
        .chartXScale(domain: range)
        .chartYScale(domain: 0...(metric.isPercentage ? 1 : max(1, (points.map(\.value).max() ?? 0) * 1.10)))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month().day())
            }
        }
        .chartYAxis {
            AxisMarks { axis in
                AxisGridLine()
                if let value = axis.as(Double.self) { AxisValueLabel { Text(metric.format(value)) } }
            }
        }
        .frame(height: 180)
    }
}
