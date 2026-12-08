import SwiftUI

struct PracticeModePicker: View {
    @Binding var mode: TrainingMode

    var body: some View {
        Picker("練習方法", selection: $mode) {
            ForEach(TrainingMode.allCases, id: \.self) { item in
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
            Text("レッスン \(number)")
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
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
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
                    Text(mode.rawValue)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 10)
                .background(mode == listMode ? yellow : muted, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(lesson.title)、\(mode.rawValue)")
            .accessibilityValue(isCleared ? "クリア済み" : "未クリア")
        }
    }
}

struct TrainingView: View {
    let repository: ContentRepository
    let onHome: () -> Void
    @State private var path: [Destination] = []
    @State private var mode: TrainingMode = .reading
    @State private var axis: Axis = .genre
    @State private var categoryIDs: [Axis: String] = [:]
    @State private var completedIDs: [TrainingMode: Set<String>] = [:]

    private struct Destination: Hashable {
        let mode: TrainingMode
        let axis: Axis
        let categoryID: String
        let lessonID: String?
    }

    private var categories: [Category] { repository.categories.filter { $0.axis == axis } }

    private var category: Category? {
        if let selected = categories.first(where: { $0.id == categoryIDs[axis] }) { return selected }
        return categories.first {
            !repository.lessons(matching: $0).isEmpty || !repository.standaloneSentences(for: $0).isEmpty
        } ?? categories.first
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Text("Training")
                        .font(.largeTitle.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)
                    PracticeModePicker(mode: $mode)
                    Picker("教材の選び方", selection: $axis) {
                        ForEach(Axis.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    categoryPicker
                    if let category { lessonChoices(for: category) }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .background(paper.ignoresSafeArea())
            .onAppear(perform: reloadCompletedLessons)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self) { target in
                let category = repository.categories.first { $0.axis == target.axis && $0.id == target.categoryID }
                let lesson = target.lessonID.flatMap { repository.lesson(id: $0) }
                StudyView(repository: repository, initialLesson: lesson, category: category, mode: target.mode) {
                    path.removeAll()
                    onHome()
                }
            }
        }
        .foregroundStyle(ink)
    }

    private func reloadCompletedLessons() {
        if let loaded = try? TrainingHistoryRepository().completedLessonIDsByMode() {
            completedIDs = loaded
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(categories) { item in
                    let selected = category?.id == item.id
                    Button {
                        categoryIDs[axis] = item.id
                    } label: {
                        VStack(spacing: 4) {
                            if let icon = item.icon {
                                Image(systemName: icon)
                                    .font(.title3.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            Text(item.label).font(.subheadline.weight(.semibold))
                            if let label = item.japaneseLabel {
                                Text(label).font(.caption)
                            }
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(selected ? yellow : .white, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .id(axis)
    }

    @ViewBuilder
    private func lessonChoices(for category: Category) -> some View {
        let lessons = repository.lessons(matching: category)
        let sentences = repository.standaloneSentences(for: category)
        if !sentences.isEmpty {
            NavigationLink(value: Destination(mode: mode, axis: axis, categoryID: category.id, lessonID: nil)) {
                Label("単文で練習", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(yellow, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
        if !lessons.isEmpty {
            Text("レッスン")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LessonPracticeList(lessons: lessons, completedIDs: completedIDs, listMode: mode) { lesson, practiceMode in
                path.append(Destination(mode: practiceMode, axis: axis, categoryID: category.id, lessonID: lesson.id))
            }
        }
        if sentences.isEmpty && lessons.isEmpty {
            ContentUnavailableView("該当する教材は準備中です", systemImage: "books.vertical")
        }
    }
}

struct AnalyticsView: View {
    let repository: ContentRepository
    private let history = TrainingHistoryRepository()
    @State private var attempts: [TrainingAttempt] = []
    @State private var writingAttempts: [WritingAttempt] = []
    @State private var unreadableCount = 0
    @State private var unreadableWritingCount = 0
    @State private var loadFailed = false
    @State private var writingLoadFailed = false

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
                Text("Analytics")
                    .font(.largeTitle.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)

                if loadFailed {
                    ContentUnavailableView("学習記録を読み込めませんでした", systemImage: "exclamationmark.triangle")
                    Button("再読み込み", action: reload)
                } else if attempts.isEmpty && writingAttempts.isEmpty && !writingLoadFailed {
                    ContentUnavailableView("学習記録はまだありません", systemImage: "chart.bar",
                                           description: Text("レッスンを終えると、記録がここに表示されます。"))
                } else if !attempts.isEmpty {
                    statisticsCard
                    if !feedback.isEmpty { difficultyCard }
                }
                if writingLoadFailed {
                    Text("Writingの記録を読み込めませんでした。")
                    Button("再読み込み", action: reload)
                } else if !writingAttempts.isEmpty {
                    writingCard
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
                                Text("\(attempt.mode.rawValue)・\(quiz.correctCount)/\(quiz.questionCount)問正解")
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
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                if unreadableCount + unreadableWritingCount > 0 {
                    Text("\(unreadableCount + unreadableWritingCount)件の記録を読み込めませんでした。")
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
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
    }

    private var difficultyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("体感難易度").font(.headline)
            LabeledContent("簡単すぎた", value: "\(feedback.filter { $0.feeling == .tooEasy }.count)")
            LabeledContent("ちょうど良かった", value: "\(feedback.filter { $0.feeling == .justRight }.count)")
            LabeledContent("難しかった", value: "\(feedback.filter { $0.feeling == .tooHard }.count)")
        }
        .padding(15)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
    }

    private var writingCard: some View {
        let stats = WritingStatistics(attempts: writingAttempts)
        let groups = Dictionary(grouping: writingAttempts, by: \.wordCount)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Writing").font(.headline).accessibilityAddTraits(.isHeader)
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
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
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
            let loaded = try history.loadWriting()
            writingAttempts = loaded.attempts
            unreadableWritingCount = loaded.unreadableCount
            writingLoadFailed = false
        } catch {
            writingLoadFailed = true
        }
    }
}
