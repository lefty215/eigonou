import SwiftUI

struct StarterView: View {
    let course: Result<[StarterLesson], Error>
    let sprints: Result<[StarterSprint], Error>
    let writing: Result<[StarterWritingQuestion], Error>
    let assessments: Result<[StarterReadingAssessment], Error>
    @AppStorage("starterSVOStageCleared") private var svoStageCleared = false
    @AppStorage("starterAddedInformationStageCleared") private var addedInformationStageCleared = false
    @AppStorage("starterThoughtsStageCleared") private var thoughtsStageCleared = false
    @AppStorage("starterReasonsStageCleared") private var reasonsStageCleared = false
    @AppStorage("starterDescribingStageCleared") private var describingStageCleared = false
    @AppStorage("starterPurposeStageCleared") private var purposeStageCleared = false
    @AppStorage("starterSVOWritingCleared") private var svoWritingCleared = false
    @AppStorage("starterAddedInformationWritingCleared") private var addedInformationWritingCleared = false
    @AppStorage("starterThoughtsWritingCleared") private var thoughtsWritingCleared = false
    @AppStorage("starterReasonsWritingCleared") private var reasonsWritingCleared = false
    @AppStorage("starterDescribingWritingCleared") private var describingWritingCleared = false
    @AppStorage("starterPurposeWritingCleared") private var purposeWritingCleared = false
    /// 手動で開閉したStageだけを記録する（例：「1+,3-」）。記録がないStageは、Readingで解放済みの最後のStageだけ開く。
    @AppStorage("starterStageExpansion") private var stageExpansion = ""
    @AppStorage(StarterReviewQueue.storageKey) private var reviewData = Data()
    @Environment(\.scenePhase) private var scenePhase
    @State private var path = NavigationPath()

    private struct SprintDestination: Hashable {
        let id: String
    }

    private struct WritingDestination: Hashable {
        let stage: StarterSprint.Stage
        let index: Int
    }
    private enum AssessmentDestination: Hashable { case reading }
    private enum ReviewDestination: Hashable { case mistakes }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    NavigationLink(value: AssessmentDestination.reading) {
                        HStack {
                            Label("読む力チェック", systemImage: "chart.bar.xaxis")
                                .font(.body.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").accessibilityHidden(true)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 54)
                        .background(yellow, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    reviewRow
                    ForEach(StarterSprint.Stage.allCases, id: \.rawValue) { stage in
                        sprintSection(stage)
                    }
                    if case .success(let lessons) = course {
                        DisclosureGroup("試作レッスン") {
                            VStack(alignment: .leading, spacing: 18) {
                                ForEach(StarterLesson.Kind.allCases, id: \.self) { kind in
                                    lessonSection(kind, lessons: lessons.filter { $0.kind == kind })
                                }
                            }
                            .padding(.top, 12)
                        }
                    }
                }
                .frame(maxWidth: 560)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .navigationDestination(for: String.self) { id in
                if case .success(let lessons) = course, let index = lessons.firstIndex(where: { $0.id == id }) {
                    let next = lessons.dropFirst(index + 1).first
                    StarterPracticeView(lesson: lessons[index], nextLessonTitle: next?.title) {
                        path = NavigationPath(next.map { [$0.id] } ?? [])
                    }
                    .id(id)
                }
            }
            .navigationDestination(for: SprintDestination.self, destination: sprintDestination)
            .navigationDestination(for: WritingDestination.self, destination: writingDestination)
            .navigationDestination(for: AssessmentDestination.self) { _ in
                switch assessments {
                case .success(let forms):
                    StarterReadingAssessmentView(forms: forms, availablePractice: availablePractice) { stage in
                        if case .success(let available) = sprints,
                           let sprint = available.first(where: { $0.stage == stage }) {
                            path.append(SprintDestination(id: sprint.id))
                        }
                    }
                case .failure:
                    ContentUnavailableView("実力チェックを読み込めませんでした", systemImage: "exclamationmark.triangle")
                }
            }
            .navigationDestination(for: ReviewDestination.self) { _ in
                StarterReviewView(available: reviewQuestions) { path = NavigationPath() }
            }
            .navigationTitle("スターター")
            .foregroundStyle(ink)
            .background(paper.ignoresSafeArea())
        }
    }

    private var reviewQuestions: [StarterReviewQuestion] {
        StarterReviewQuestion.all(sprints: (try? sprints.get()) ?? [], writing: (try? writing.get()) ?? [])
    }

    /// 復習する問題があるときだけ表示する。日付が変わったら件数を更新するため、scenePhaseも参照する。
    @ViewBuilder
    private var reviewRow: some View {
        let _ = scenePhase
        let queue = StarterReviewQueue(data: reviewData)
        let dueCount = queue.dueIDs().count
        if dueCount > 0 {
            NavigationLink(value: ReviewDestination.mistakes) {
                HStack {
                    Label("間違えた問題の復習", systemImage: "arrow.counterclockwise")
                        .font(.body.weight(.semibold))
                    Spacer()
                    Text("\(dueCount)問")
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 54)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        } else if let next = queue.nextDue {
            HStack {
                Label("間違えた問題の復習", systemImage: "arrow.counterclockwise")
                Spacer()
                Text("次は\(StarterReviewQueue.dayText(next))")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .accessibilityElement(children: .combine)
        }
    }

    private func sprintSection(_ stage: StarterSprint.Stage) -> some View {
        let expanded = isExpanded(stage)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation { setExpanded(!expanded, for: stage) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(stage.title).font(.title2.bold())
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.body.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    if !expanded && (readingCleared(stage) || writingCleared(stage)) {
                        HStack(spacing: 12) {
                            if readingCleared(stage) { clearedLabel("読む クリア") }
                            if writingCleared(stage) { clearedLabel("書く クリア") }
                        }
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(expanded ? "開いています" : "閉じています")
            if expanded { stageContent(stage) }
        }
    }

    private func clearedLabel(_ title: String) -> some View {
        Label(title, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
    }

    private func isExpanded(_ stage: StarterSprint.Stage) -> Bool {
        let saved = stageExpansion.split(separator: ",")
        if saved.contains("\(stage.rawValue)+") { return true }
        if saved.contains("\(stage.rawValue)-") { return false }
        return stage == StarterSprint.Stage.allCases.last(where: readingUnlocked)
    }

    private func setExpanded(_ expanded: Bool, for stage: StarterSprint.Stage) {
        let others = stageExpansion.split(separator: ",").filter { !$0.hasPrefix("\(stage.rawValue)") }
        stageExpansion = (others + ["\(stage.rawValue)\(expanded ? "+" : "-")"]).joined(separator: ",")
    }

    @ViewBuilder
    private func stageContent(_ stage: StarterSprint.Stage) -> some View {
        Text(stageDescription(stage))
        if !readingUnlocked(stage) {
            Label("ステージ\(stage.rawValue - 1)の「読む」をクリアすると解放", systemImage: "lock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if case .success(let available) = sprints {
            HStack {
                Text("読む").font(.subheadline.weight(.semibold))
                Spacer()
                if readingCleared(stage) { clearedLabel("読む クリア") }
            }
            ForEach(available.filter { $0.stage == stage }) { sprint in
                NavigationLink(value: SprintDestination(id: sprint.id)) {
                    HStack {
                        Text(sprint.title).font(.body.weight(.semibold))
                        Spacer()
                        Text("\(sprint.questions.count)問").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 54)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        } else {
            Text("練習問題を読み込めませんでした。").foregroundStyle(.secondary)
        }
        writingLink(for: stage)
    }

    @ViewBuilder
    private func writingLink(for stage: StarterSprint.Stage) -> some View {
        if case .success(let questions) = writing {
            let sprintCount = questions.filter { $0.stage == stage }.count / StarterSprint.questionCount
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("書く").font(.subheadline.weight(.semibold))
                    Spacer()
                    if writingCleared(stage) { clearedLabel("書く クリア") }
                }
                if !writingUnlocked(stage) {
                    Label("ステージ\(stage.rawValue - 1)の「書く」をクリアすると解放", systemImage: "lock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(0..<sprintCount, id: \.self) { index in
                        NavigationLink(value: WritingDestination(stage: stage, index: index)) {
                            HStack {
                                Text("スプリント\(index + 1)").font(.body.weight(.semibold))
                                Spacer()
                                Text("\(StarterSprint.questionCount)問").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 54)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } else {
            Text("「書く」の問題を読み込めませんでした。").foregroundStyle(.secondary)
        }
    }

    private func writingCleared(_ stage: StarterSprint.Stage) -> Bool {
        switch stage {
        case .svo: svoWritingCleared
        case .addedInformation: addedInformationWritingCleared
        case .thoughts: thoughtsWritingCleared
        case .reasons: reasonsWritingCleared
        case .describing: describingWritingCleared
        case .purpose: purposeWritingCleared
        }
    }

    private func writingUnlocked(_ stage: StarterSprint.Stage) -> Bool {
        StarterSprint.Stage(rawValue: stage.rawValue - 1).map(writingCleared) ?? true
    }

    @ViewBuilder
    private func writingDestination(_ destination: WritingDestination) -> some View {
        if case .success(let questions) = writing,
           writingUnlocked(destination.stage) {
            let stage = destination.stage
            let stageQuestions = questions.filter { $0.stage == stage }
            let sprintSize = StarterSprint.questionCount
            let sprintCount = stageQuestions.count / sprintSize
            if (0..<sprintCount).contains(destination.index) {
                let start = destination.index * sprintSize
                let sprint = Array(stageQuestions[start..<(start + sprintSize)])
                let next = (destination.index + 1) % sprintCount
                let nextStage = StarterSprint.Stage(rawValue: stage.rawValue + 1)
                StarterWritingSprintView(
                    questions: sprint, stage: stage, number: destination.index + 1,
                    onClear: {
                        switch stage {
                        case .svo: svoWritingCleared = true
                        case .addedInformation: addedInformationWritingCleared = true
                        case .thoughts: thoughtsWritingCleared = true
                        case .reasons: reasonsWritingCleared = true
                        case .describing: describingWritingCleared = true
                        case .purpose: purposeWritingCleared = true
                        }
                    },
                    onContinue: sprintCount > 1
                        ? { path = NavigationPath([WritingDestination(stage: stage, index: next)]) } : nil,
                    onNextStage: nextStage.map { item in
                        { path.append(WritingDestination(stage: item, index: 0)) }
                    }
                )
                .id(destination)
            }
        }
    }

    private func stageDescription(_ stage: StarterSprint.Stage) -> String {
        switch stage {
        case .svo: "「誰が・何をする・何に」を、英語の順番でつかむ。"
        case .addedInformation: "「誰が何をする」でつかんだ意味に「どこで」か「いつ」を一つ足す。"
        case .thoughts: "誰が考えていて、その内容では誰が何をするのかをつかむ。"
        case .reasons: "先に行動をつかみ、becauseの後ろで理由を受け取る。"
        case .describing: "人や物を先につかみ、後ろの説明で「どの人か・どの物か」をしぼる。"
        case .purpose: "toの後ろで「何のために」や「何をしてほしいか」を受け取る。"
        }
    }

    private func readingCleared(_ stage: StarterSprint.Stage) -> Bool {
        switch stage {
        case .svo: svoStageCleared
        case .addedInformation: addedInformationStageCleared
        case .thoughts: thoughtsStageCleared
        case .reasons: reasonsStageCleared
        case .describing: describingStageCleared
        case .purpose: purposeStageCleared
        }
    }

    private func readingUnlocked(_ stage: StarterSprint.Stage) -> Bool {
        StarterSprint.Stage(rawValue: stage.rawValue - 1).map(readingCleared) ?? true
    }

    private func availablePractice(_ stage: StarterSprint.Stage) -> StarterSprint.Stage {
        var available = stage
        while !readingUnlocked(available), let earlier = StarterSprint.Stage(rawValue: available.rawValue - 1) {
            available = earlier
        }
        return available
    }

    @ViewBuilder
    private func sprintDestination(_ destination: SprintDestination) -> some View {
        if case .success(let available) = sprints,
           let sprint = available.first(where: { $0.id == destination.id }),
           readingUnlocked(sprint.stage) {
            let sameStage = available.filter { $0.stage == sprint.stage }
            let next = sameStage.drop(while: { $0.id != sprint.id }).dropFirst().first ?? sameStage.first
            let nextStage = available.first { $0.stage.rawValue == sprint.stage.rawValue + 1 }
            StarterSprintView(
                sprint: sprint,
                onClear: {
                    switch sprint.stage {
                    case .svo: svoStageCleared = true
                    case .addedInformation: addedInformationStageCleared = true
                    case .thoughts: thoughtsStageCleared = true
                    case .reasons: reasonsStageCleared = true
                    case .describing: describingStageCleared = true
                    case .purpose: purposeStageCleared = true
                    }
                },
                onContinue: next.flatMap { item in
                    item.id == sprint.id ? nil : { path = NavigationPath([SprintDestination(id: item.id)]) }
                },
                onNextStage: nextStage.map { item in { path.append(SprintDestination(id: item.id)) } }
            )
            .id(sprint.id)
        }
    }

    private func lessonSection(_ kind: StarterLesson.Kind, lessons: [StarterLesson]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !lessons.isEmpty {
                Text(kind.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(lessons) { lesson in
                    NavigationLink(value: lesson.id) {
                        HStack(spacing: 10) {
                            Text(lesson.title)
                                .font(.body.weight(.semibold))
                            Spacer()
                            Text("\(lesson.sentences.count)文")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 54)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct StarterPracticeView: View {
    private enum Pace: Int, CaseIterable, Identifiable {
        case manual = 0
        case slow = 1800
        case standard = 1200
        case fast = 800

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .manual: "自分のペース"
            case .slow: "ゆっくり（1.8秒）"
            case .standard: "標準（1.2秒）"
            case .fast: "速い（0.8秒）"
            }
        }
    }

    private struct Chunk {
        let text: String
        let sentenceNumber: Int
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var pace: Pace = .manual
    @State private var chunks: [Chunk] = []
    @State private var position = 0
    @State private var paused = false
    @State private var answer: Int?

    let lesson: StarterLesson
    let nextLessonTitle: String?
    let onDone: () -> Void

    private var currentChunk: Chunk? {
        chunks.indices.contains(position) ? chunks[position] : nil
    }

    private var isAutoPlaying: Bool {
        pace != .manual && currentChunk != nil && !paused && scenePhase == .active
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if chunks.isEmpty {
                    Picker("チャンクの表示", selection: $pace) {
                        ForEach(Pace.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    StudyButton("開始", highlighted: true, systemImage: "play", action: start)
                } else if let chunk = currentChunk {
                    Text("\(chunk.sentenceNumber) / \(lesson.sentences.count) 文")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(chunk.text)
                        .font(.title2.weight(.semibold))
                        .padding(20)
                        .frame(maxWidth: .infinity, minHeight: 144)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    if pace == .manual {
                        StudyButton("次へ", highlighted: true) { position += 1 }
                    } else {
                        StudyButton(paused ? "再開" : "一時停止", highlighted: true,
                                    systemImage: paused ? "play" : "pause") { paused.toggle() }
                    }
                } else {
                    completion
                }
            }
            .frame(maxWidth: 560)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle(lesson.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: isAutoPlaying) {
            guard isAutoPlaying else { return }
            while isAutoPlaying {
                do {
                    try await Task.sleep(for: .milliseconds(pace.rawValue))
                    try Task.checkCancellation()
                } catch {
                    return
                }
                guard isAutoPlaying else { return }
                position += 1
            }
        }
    }

    private var completion: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("読了").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let check = lesson.check {
                Text(check.question).font(.headline)
                ForEach(check.choices.indices, id: \.self) { index in
                    StudyButton(check.choices[index], highlighted: answer == index) { answer = index }
                        .disabled(answer != nil)
                }
                if let answer {
                    Text(answer == check.answer ? "正解です。" : "正解は「\(check.choices[check.answer])」です。")
                        .font(.body.weight(.semibold))
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            if lesson.check == nil || answer != nil {
                if let nextLessonTitle {
                    StudyButton("次のレッスン", highlighted: true, action: onDone)
                        .accessibilityHint(nextLessonTitle)
                } else {
                    StudyButton("スターターに戻る", highlighted: true, action: onDone)
                }
            }
            StudyButton("もう一度読む", action: start)
        }
    }

    private func start() {
        chunks = lesson.practiceSentences.enumerated().flatMap { number, line in
            line.chunks.map { Chunk(text: $0.trimmingCharacters(in: .whitespacesAndNewlines),
                                    sentenceNumber: number + 1) }
        }
        position = 0
        paused = false
        answer = nil
    }
}

struct StarterSprintView: View {
    @AppStorage(StarterReviewQueue.storageKey) private var reviewData = Data()
    @State private var session: StarterSprintSession
    let today: TodayStepAction?
    let onClear: () -> Void
    let onContinue: (() -> Void)?
    let onNextStage: (() -> Void)?

    init(sprint: StarterSprint, today: TodayStepAction? = nil, onClear: @escaping () -> Void,
         onContinue: (() -> Void)?, onNextStage: (() -> Void)?) {
        _session = State(initialValue: StarterSprintSession(sprint: sprint))
        self.today = today
        self.onClear = onClear
        self.onContinue = onContinue
        self.onNextStage = onNextStage
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch session.phase {
                    case .ready: introduction
                    case .reading, .check, .feedback:
                        StarterReadingQuestionView(
                            session: $session,
                            progress: "\(session.questionIndex + 1) / \(session.sprint.questions.count) 問",
                            nextTitle: session.questionIndex + 1 == session.sprint.questions.count ? "結果を見る" : "次の問題へ"
                        ) { session.advanceQuestion() }
                    case .finished: result
                    }
                }
                .id("sprint-top")
                .frame(maxWidth: 560)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: session.phase) {
                proxy.scrollTo("sprint-top", anchor: .top)
                if session.passed { onClear() }
                if session.phase == .finished { today?.onDone() }
                if session.phase == .feedback {
                    var queue = StarterReviewQueue(data: reviewData)
                    let correct = session.answer == session.question.check.answer
                    queue.recordPractice(session.question.id, correct: correct)
                    reviewData = queue.data
                    saveStarterAttempt(session.question.id, mode: .reading, correct: correct)
                }
            }
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle(session.sprint.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var introduction: some View {
        let example: (instruction: String, english: String, meaning: String) = switch session.sprint.stage {
        case .svo: ("「誰が → 何をする → 何を・誰に」の順に意味を受け取ります。",
                    "I / read / the book.", "私が → 読む → その本を")
        case .addedInformation: ("誰が何をしたかを頭に残して、最後の「どこで」か「いつ」を足します。",
                                 "I / found / my keys / under the bed.", "鍵を見つけた → ベッドの下で")
        case .thoughts: ("考えている人をつかみ、その人が思っている内容を後ろから受け取ります。",
                         "I think / the boy / likes / the book.", "私が思う → 男の子がその本を気に入っている")
        case .reasons: ("何をしたかをつかみ、becauseの後ろで理由を受け取ります。",
                        "I / took / the bus / because it was raining.", "バスに乗った → 雨が降っていたから")
        case .describing: ("人や物をつかみ、後ろの説明でどの人・どの物かをしぼります。",
                           "I / know / the man / who lives next door.", "男性を知っている → 隣に住んでいる人")
        case .purpose: ("何をしたかをつかみ、toの後ろで目的やしてほしいことを受け取ります。",
                        "I / went / to the shop / to buy milk.", "店に行った → 牛乳を買うために")
        }

        return VStack(alignment: .leading, spacing: 12) {
            Text(session.sprint.stage.title).font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(example.instruction)
            VStack(alignment: .leading, spacing: 6) {
                Text(example.english)
                    .font(.title3.weight(.semibold))
                Text(example.meaning)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            Text("1文ずつ意味を確認します。全\(session.sprint.questions.count)問中\(StarterSprint.passingScore)問以上でクリアです。")
            StudyButton("スプリントを始める", highlighted: true, systemImage: "play") { session.start() }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(session.passed ? "ステージ\(session.sprint.stage.rawValue) クリア" : "スプリント完了",
                  systemImage: session.passed ? "checkmark.circle.fill" : "flag")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("\(session.score) / \(session.sprint.questions.count)問正解")
                .font(.title2.monospacedDigit())
            StarterReviewNotice(mistakes: session.sprint.questions.count - session.score)
            if session.passed, let onNextStage {
                StudyButton("次のステージへ", highlighted: true, action: onNextStage)
            } else if !session.passed {
                Text("クリアには\(StarterSprint.passingScore)問以上の正解が必要です。")
                    .foregroundStyle(.secondary)
            }
            if let today {
                StudyButton(today.nextTitle, highlighted: true, action: today.onNext)
            } else if let onContinue {
                let title = switch session.sprint.stage {
                case .svo: "「誰が何をする」をもう10問"
                case .addedInformation: "場所・時間をもう10問"
                case .thoughts, .reasons, .describing, .purpose: "もう10問"
                }
                StudyButton(title, highlighted: !session.passed || onNextStage == nil, action: onContinue)
            } else {
                StudyButton("もう一度練習する", highlighted: true) {
                    session = StarterSprintSession(sprint: session.sprint)
                }
            }
        }
    }
}

/// Readingの1問分（英文、確認問題、答え）。スプリントと復習で共用する。
struct StarterReadingQuestionView: View {
    @Binding var session: StarterSprintSession
    let progress: String
    let nextTitle: String
    let onNext: () -> Void

    var body: some View {
        switch session.phase {
        case .reading: reading
        case .check: comprehensionCheck
        case .feedback: feedback
        case .ready, .finished: EmptyView()
        }
    }

    private var progressText: some View {
        Text(progress)
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private var reading: some View {
        VStack(alignment: .leading, spacing: 12) {
            progressText
            Text(session.question.chunks[session.chunkIndex])
                .font(.title2.weight(.semibold))
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: 124)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
            if session.isLastChunk {
                Toggle("単語はわかる", isOn: $session.knowsWords).tint(ink)
                StudyButton("意味はだいたいわかった", highlighted: true) {
                    session.showQuestion(understoodMeaning: true)
                }
                StudyButton("意味に自信がない") { session.showQuestion(understoodMeaning: false) }
            } else {
                StudyButton("次へ", highlighted: true) { session.advanceChunk() }
            }
        }
    }

    private var comprehensionCheck: some View {
        VStack(alignment: .leading, spacing: 12) {
            progressText
            let check = session.question.check
            Text(check.question).font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(check.choices.indices, id: \.self) { index in
                StudyButton(check.choices[index]) { session.submit(index) }
            }
        }
    }

    private var feedback: some View {
        let question = session.question
        let correct = session.answer == question.check.answer

        return VStack(alignment: .leading, spacing: 12) {
            progressText
            Label(correct ? "正解" : "答えを確認", systemImage: correct ? "checkmark.circle.fill" : "info.circle")
                .font(.title2.bold())
                .foregroundStyle(correct ? .green : ink)
                .accessibilityAddTraits(.isHeader)
            if !correct {
                Text("正解は「\(question.check.choices[question.check.answer])」です。")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(question.chunks.joined(separator: " / ")).font(.headline)
                Text(question.meaning)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            if !correct && session.knowsWords {
                Text(readingHint)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if correct && !session.understoodMeaning {
                Text("自信がないと感じた文でも、質問には正解できました。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            StudyButton(nextTitle,
                        highlighted: true) { onNext() }
        }
    }

    private var readingHint: String {
        switch session.sprint.stage {
        case .svo: "最初のチャンクが誰を表しているかを押さえて、動作と対象を続けてみましょう。"
        case .addedInformation: "誰が何をしたかを頭に残し、最後のチャンクが場所と時間のどちらを表すか考えてみましょう。"
        case .thoughts: "思っている人と、その内容の中で動作をする人を順に押さえてみましょう。"
        case .reasons: "becauseの前で行動をつかみ、後ろでその理由を確かめましょう。"
        case .describing: "後ろの説明が、どの人・どの物についてのものか確かめましょう。"
        case .purpose: "toの後ろの動作が何のためか、誰がする動作かを確かめましょう。"
        }
    }
}

struct StarterWritingSprintView: View {
    @AppStorage(StarterReviewQueue.storageKey) private var reviewData = Data()
    @State private var session: StarterWritingSprintSession
    @State private var hasStarted = false
    @State private var explanation: Sentence?
    let stage: StarterSprint.Stage
    let number: Int
    let today: TodayStepAction?
    let onClear: () -> Void
    let onContinue: (() -> Void)?
    let onNextStage: (() -> Void)?

    init(questions: [StarterWritingQuestion], stage: StarterSprint.Stage, number: Int,
         today: TodayStepAction? = nil, onClear: @escaping () -> Void,
         onContinue: (() -> Void)?, onNextStage: (() -> Void)?) {
        _session = State(initialValue: StarterWritingSprintSession(questions: questions))
        self.stage = stage
        self.number = number
        self.today = today
        self.onClear = onClear
        self.onContinue = onContinue
        self.onNextStage = onNextStage
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !hasStarted {
                        Text(stage.title).font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(stage.writingInstruction)
                        Text("途中でも「答え合わせ」で語順を確認できます。全単語を並べて最初に答え合わせしたときの正誤を得点にします。")
                        Text("\(session.questions.count)問中\(StarterSprint.passingScore)問以上でクリアです。")
                            .font(.subheadline)
                        StudyButton("スプリントを始める", highlighted: true, systemImage: "play") { hasStarted = true }
                    } else if let question = session.question {
                        Text("\(session.attempts.count + 1) / \(session.questions.count) 問")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        WritingExercise(
                            sentence: question.sentence,
                            nextTitle: session.attempts.count + 1 == session.questions.count ? "結果を見る" : "次の問題へ",
                            isStarter: true,
                            onExplain: { explanation = question.sentence }
                        ) { attempt in
                            var queue = StarterReviewQueue(data: reviewData)
                            queue.recordPractice(question.id, correct: attempt.firstFinalCorrect)
                            reviewData = queue.data
                            saveStarterAttempt(question.id, mode: .writing, correct: attempt.firstFinalCorrect)
                            session.advance(with: attempt)
                            if session.passed { onClear() }
                            if session.question == nil { today?.onDone() }
                        }
                        .id(question.id)
                    } else {
                        result
                    }
                }
                .id("writing-sprint-top")
                .frame(maxWidth: 560)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: session.attempts.count) { proxy.scrollTo("writing-sprint-top", anchor: .top) }
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle("書く スプリント\(number)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $explanation) { sentence in
            StarterWritingExplanation(sentence: sentence, stage: stage) { explanation = nil }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(session.passed ? "ステージ\(stage.rawValue) 書く クリア" : "スプリント完了",
                  systemImage: session.passed ? "checkmark.circle.fill" : "flag")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("全単語を並べた最初の答え合わせで \(session.score) / \(session.questions.count)問正解")
                .font(.title3.monospacedDigit())
            StarterReviewNotice(mistakes: session.questions.count - session.score)
            if !session.passed {
                Text("クリアには\(StarterSprint.passingScore)問以上の正解が必要です。")
                    .foregroundStyle(.secondary)
            }
            if session.passed, let onNextStage {
                StudyButton("ステージ\(stage.rawValue + 1)の「書く」へ", highlighted: true, action: onNextStage)
            }
            if let today {
                StudyButton(today.nextTitle, highlighted: true, action: today.onNext)
            } else {
                if let onContinue {
                    StudyButton("「書く」をもう10問", highlighted: !session.passed || onNextStage == nil, action: onContinue)
                }
                StudyButton("同じスプリントをやり直す", highlighted: onContinue == nil) {
                    session = StarterWritingSprintSession(questions: session.questions)
                    hasStarted = false
                }
            }
        }
    }
}

extension StarterSprint.Stage {
    var writingInstruction: String {
        switch self {
        case .svo: "日本語を見て「誰が → 何をする → 何を・誰に」の順に単語を並べます。"
        case .addedInformation: "日本語を見て「誰が何をする」を組み立て、場所か時間を文末に一つ足します。"
        case .thoughts: "「誰が思っているか」を最初に置き、思っている内容を「誰が何をする」の形で続けます。"
        case .reasons: "日本語を見て先に行動を組み立て、becauseの後ろに理由を続けます。"
        case .describing: "日本語を見て、人や物を先に置き、その説明をすぐ後ろに続けます。"
        case .purpose: "日本語を見て先に行動や相手を組み立て、最後にtoで目的やしてほしいことを足します。"
        }
    }
}

struct StarterWritingExplanation: View {
    let sentence: Sentence
    let stage: StarterSprint.Stage
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(sentence.chunks.joined(separator: " / ")).font(.title3.bold())
                    Text(sentence.translation)
                    Text(stage.writingInstruction).foregroundStyle(.secondary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("解説")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる", action: onClose)
                }
            }
        }
    }
}

private struct StarterReadingAssessmentView: View {
    @AppStorage("starterReadingAssessmentHistory") private var storedHistory = Data()

    let forms: [StarterReadingAssessment]
    let availablePractice: (StarterSprint.Stage) -> StarterSprint.Stage
    let onPractice: (StarterSprint.Stage) -> Void

    private var history: StarterReadingAssessmentHistory? {
        storedHistory.isEmpty ? StarterReadingAssessmentHistory()
            : try? JSONDecoder().decode(StarterReadingAssessmentHistory.self, from: storedHistory)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let history {
                        assessment(history)
                    } else {
                        Text("実力チェックの記録を読み込めませんでした。")
                    }
                }
                .id("reading-assessment-top")
                .frame(maxWidth: 560)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: history?.active?.answers.count) {
                proxy.scrollTo("reading-assessment-top", anchor: .top)
            }
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle("読む力チェック")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    @ViewBuilder
    private func assessment(_ history: StarterReadingAssessmentHistory) -> some View {
        if let attempt = history.active {
            if let form = forms.first(where: { $0.id == attempt.formID }),
               let question = attempt.question(in: form) {
                assessmentQuestion(attempt, question: question, form: form)
            } else {
                Text("途中の実力チェックを読み込めませんでした。")
            }
        } else {
            if let latest = history.results.last {
                assessmentResult(latest, previous: history.results.dropLast().last)
            } else {
                Text("今の読む力を確かめる").font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("ステージ1〜3の初見問題を各\(StarterReadingAssessment.questionsPerStage)問ずつ解きます。次回は別の問題で比べられます。")
            }
            if history.nextForm(in: forms) != nil {
                StudyButton(history.results.isEmpty ? "実力チェックを始める" : "別の問題で実力をチェック",
                            highlighted: history.results.isEmpty) {
                    save { $0.start(in: forms) }
                }
                Text("初見セット 残り\(forms.count - history.results.count)回")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("今回用意した初見セットはすべて受検済みです。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func assessmentQuestion(_ attempt: StarterReadingAssessmentHistory.Attempt,
                                    question: StarterReadingAssessment.Item,
                                    form: StarterReadingAssessment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(attempt.answers.count + 1) / \(form.items.count) 問")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            if let chunk = attempt.chunk(in: form) {
                Text(chunk)
                    .font(.title2.weight(.semibold))
                    .padding(20)
                    .frame(maxWidth: .infinity, minHeight: 124)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                StudyButton(attempt.chunkIndex == question.chunks.count - 1 ? "問題へ" : "次へ", highlighted: true) {
                    save { $0.advance(in: form) }
                }
            } else {
                Text(question.check.question).font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(question.check.choices.indices, id: \.self) { index in
                    StudyButton(question.check.choices[index]) {
                        save { $0.answer(index, questionID: question.id, in: form) }
                    }
                }
            }
        }
    }

    private func assessmentResult(_ latest: StarterReadingAssessmentHistory.Result,
                                  previous: StarterReadingAssessmentHistory.Result?) -> some View {
        let recommended = latest.suggestedStage
        let available = availablePractice(recommended)
        return VStack(alignment: .leading, spacing: 12) {
            Text("実力チェックの結果").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(previous == nil ? "初回の記録です。次回から前回との差が表示されます。"
                 : "前回と今回で、同じステージの初見問題の正解数を比べます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(StarterReadingAssessment.stages, id: \.rawValue) { stage in
                VStack(alignment: .leading, spacing: 6) {
                    Text(stage.title).font(.headline)
                    Text("今回 \(latest.score(for: stage)) / \(StarterReadingAssessment.questionsPerStage)問正解")
                        .font(.body.monospacedDigit())
                    if let previous, let change = latest.change(for: stage, from: previous) {
                        let delta = change == 0 ? "増減なし" : "\(change > 0 ? "+" : "")\(change)問"
                        Text("前回 \(previous.score(for: stage))問正解（\(delta)）")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
            }
            Text("次の練習").font(.headline).accessibilityAddTraits(.isHeader)
            Text(recommended.title)
            if available != recommended {
                Text("このステージを解放するには、まずステージ\(available.rawValue)の「読む」を練習します。")
                    .font(.subheadline)
            }
            StudyButton("ステージ\(available.rawValue)の「読む」へ", highlighted: true) { onPractice(available) }
        }
    }

    private func save(_ change: (inout StarterReadingAssessmentHistory) -> Void) {
        guard var history else { return }
        change(&history)
        if let encoded = try? JSONEncoder().encode(history) { storedHistory = encoded }
    }
}
