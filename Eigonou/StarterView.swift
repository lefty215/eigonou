import SwiftUI

/// 銅の冠の色。
private let bronze = Color(red: 0.722, green: 0.451, blue: 0.200)

extension StarterTopic {
    /// 画面に出す名前。組み合わせが始まるところからは、前に銅の冠を付ける。
    var titleText: Text {
        guard crowned else { return Text(title) }
        let crown = Text(Image(systemName: "crown.fill")).foregroundStyle(bronze).accessibilityLabel("銅の冠")
        return Text("\(crown) \(title)")
    }
}

extension StarterSprint.Stage {
    var titleText: Text { topic.titleText }
}

struct StarterView: View {
    let course: Result<[StarterLesson], Error>
    let sprints: Result<[StarterSprint], Error>
    let writing: Result<[StarterWritingQuestion], Error>
    let assessments: Result<[StarterReadingAssessment], Error>
    let spinouts: [StarterSpinout]
    @AppStorage("starterSVOStageCleared") private var svoStageCleared = false
    @AppStorage("starterAddedInformationStageCleared") private var addedInformationStageCleared = false
    @AppStorage("starterThoughtsStageCleared") private var thoughtsStageCleared = false
    @AppStorage("starterReasonsStageCleared") private var reasonsStageCleared = false
    @AppStorage("starterDescribingStageCleared") private var describingStageCleared = false
    @AppStorage("starterPurposeStageCleared") private var purposeStageCleared = false
    @AppStorage("starterLongSubjectStageCleared") private var longSubjectStageCleared = false
    @AppStorage("starterCombinedStageCleared") private var combinedStageCleared = false
    @AppStorage("starterSVOWritingCleared") private var svoWritingCleared = false
    @AppStorage("starterAddedInformationWritingCleared") private var addedInformationWritingCleared = false
    @AppStorage("starterThoughtsWritingCleared") private var thoughtsWritingCleared = false
    @AppStorage("starterReasonsWritingCleared") private var reasonsWritingCleared = false
    @AppStorage("starterDescribingWritingCleared") private var describingWritingCleared = false
    @AppStorage("starterPurposeWritingCleared") private var purposeWritingCleared = false
    @AppStorage("starterLongSubjectWritingCleared") private var longSubjectWritingCleared = false
    @AppStorage("starterCombinedWritingCleared") private var combinedWritingCleared = false
    /// 手動で開閉したStageだけを記録する（例：「1+,3-」）。記録がないStageは、Readingで解放済みの最後のStageだけ開く。
    @AppStorage("starterStageExpansion") private var stageExpansion = ""
    /// 開閉していないうちは、解放済みなら開く。
    @AppStorage("starterSpinoutsExpanded") private var spinoutsExpanded: Bool?
    @AppStorage("starterNoJapaneseExpanded") private var noJapaneseExpanded: Bool?
    @AppStorage(StarterClearedSprints.storageKey) private var clearedSprints = StarterClearedSprints()
    @AppStorage(StarterReviewQueue.storageKey) private var reviewData = Data()
    @Environment(\.scenePhase) private var scenePhase
    /// マスターアカウントでは、クリアしていなくても全部開く。クリアの記録は変えない。
    @Environment(AdminSession.self) private var admin
    @State private var path = NavigationPath()

    private struct SprintDestination: Hashable {
        let id: String
    }

    private struct WritingDestination: Hashable {
        let stage: StarterSprint.Stage
        let index: Int
    }
    private struct SpinoutDestination: Hashable { let id: String }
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
                        .background(sky, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    reviewRow
                    ForEach(StarterSprint.Stage.allCases, id: \.rawValue) { stage in
                        sprintSection(stage)
                        if stage == .purpose && !spinouts.isEmpty { spinoutSection }
                        if stage == .combined && !noJapaneseSprints.isEmpty { noJapaneseSection }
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
            .navigationDestination(for: SpinoutDestination.self) { destination in
                if let series = spinouts.first(where: { $0.id == destination.id }) {
                    StarterSpinoutView(series: series, cleared: clearedSprints,
                                       readingUnlocked: admin.isAdmin || purposeStageCleared,
                                       writingUnlocked: admin.isAdmin || purposeWritingCleared)
                }
            }
            .navigationDestination(for: StarterExtraSprint.self, destination: extraSprintDestination)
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
                .background(CardSurface(cornerRadius: 12))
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

    private var noJapaneseSprints: [StarterWritingSprint] {
        StarterWritingSprint.make(((try? writing.get()) ?? []).filter { !$0.showsJapanese })
    }

    private var spinoutSection: some View {
        let unlocked = admin.isAdmin || purposeStageCleared || purposeWritingCleared
        let expanded = spinoutsExpanded ?? unlocked
        return VStack(alignment: .leading, spacing: 12) {
            extraHeader("スピンアウト", expanded: expanded) { spinoutsExpanded = !expanded }
            if expanded {
                Text("いろいろな形の文に広げる、\(spinouts.count)つのシリーズ。どれから始めても、飛ばしてステージ7へ進んでもかまいません。")
                if !unlocked { lockLabel("ステージ6をクリアすると解放") }
                ForEach(unlocked ? spinouts : []) { series in
                    NavigationLink(value: SpinoutDestination(id: series.id)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(series.title).font(.body.weight(.semibold))
                                Text("読む \(clearedSprints.count(in: series.readingSprints.map(\.id)))/\(series.readingSprints.count)　書く \(clearedSprints.count(in: series.writingSprints.map(\.id)))/\(series.writingSprints.count)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").accessibilityHidden(true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 54)
                        .background(CardSurface(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var noJapaneseSection: some View {
        let unlocked = admin.isAdmin || combinedWritingCleared
        let expanded = noJapaneseExpanded ?? unlocked
        return VStack(alignment: .leading, spacing: 12) {
            extraHeader(StarterWritingQuestion.noJapaneseTopic.title, expanded: expanded) { noJapaneseExpanded = !expanded }
            if expanded {
                Text("日本語を見ずに、並んだ単語だけで英文を作る。意味は、解いたあとに出ます。")
                if !unlocked { lockLabel("ステージ8の「書く」をクリアすると解放") }
                ForEach(unlocked ? noJapaneseSprints : []) { sprint in
                    StarterExtraSprintRow(sprint: .writing(sprint.id), title: "スプリント\(sprint.number)",
                                          cleared: clearedSprints.contains(sprint.id))
                }
            }
        }
    }

    private func extraHeader(_ title: String, expanded: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation { action() }
        } label: {
            HStack {
                Text(title).font(.title2.bold())
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(expanded ? "開いています" : "閉じています")
    }

    private func lockLabel(_ title: String) -> some View {
        Label(title, systemImage: "lock")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    /// スピンアウトと、日本語なしのスプリント。続きは同じシリーズの次へ進み、最後まで来たら終わる。
    @ViewBuilder
    private func extraSprintDestination(_ destination: StarterExtraSprint) -> some View {
        switch destination {
        case .reading(let id):
            if let series = spinouts.first(where: { $0.readingSprints.contains { $0.id == id } }),
               let index = series.readingSprints.firstIndex(where: { $0.id == id }) {
                let next = series.readingSprints.dropFirst(index + 1).first
                StarterSprintView(sprint: series.readingSprints[index],
                                  onClear: { clearedSprints.insert(id) },
                                  onContinue: next.map { item in { replaceLast(with: .reading(item.id)) } },
                                  onNextStage: nil)
                    .id(id)
            }
        case .writing(let id):
            let groups = spinouts.map(\.writingSprints) + [noJapaneseSprints]
            if let sprints = groups.first(where: { $0.contains { $0.id == id } }),
               let index = sprints.firstIndex(where: { $0.id == id }) {
                let next = sprints.dropFirst(index + 1).first
                StarterWritingSprintView(questions: sprints[index].questions, number: sprints[index].number,
                                         onClear: { clearedSprints.insert(id) },
                                         onContinue: next.map { item in { replaceLast(with: .writing(item.id)) } },
                                         onNextStage: nil)
                    .id(id)
            }
        }
    }

    private func replaceLast(with sprint: StarterExtraSprint) {
        var updated = path
        updated.removeLast()
        updated.append(sprint)
        path = updated
    }

    private func sprintSection(_ stage: StarterSprint.Stage) -> some View {
        let expanded = isExpanded(stage)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation { setExpanded(!expanded, for: stage) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        stage.titleText.font(.title2.bold())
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
        return stage == StarterSprint.Stage.allCases.last(where: previousReadingCleared)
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
                    .background(CardSurface(cornerRadius: 12))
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
                            .background(CardSurface(cornerRadius: 12))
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
        case .longSubject: longSubjectWritingCleared
        case .combined: combinedWritingCleared
        }
    }

    private func writingUnlocked(_ stage: StarterSprint.Stage) -> Bool {
        admin.isAdmin || (StarterSprint.Stage(rawValue: stage.rawValue - 1).map(writingCleared) ?? true)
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
                    questions: sprint, number: destination.index + 1,
                    onClear: {
                        switch stage {
                        case .svo: svoWritingCleared = true
                        case .addedInformation: addedInformationWritingCleared = true
                        case .thoughts: thoughtsWritingCleared = true
                        case .reasons: reasonsWritingCleared = true
                        case .describing: describingWritingCleared = true
                        case .purpose: purposeWritingCleared = true
                        case .longSubject: longSubjectWritingCleared = true
                        case .combined: combinedWritingCleared = true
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
        case .longSubject: "長い主語を最後まで受け取ってから、「どうした」につなぐ。"
        case .combined: "場所、理由、説明、目的など、ここまでの形を1つの文で受け取る。"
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
        case .longSubject: longSubjectStageCleared
        case .combined: combinedStageCleared
        }
    }

    private func readingUnlocked(_ stage: StarterSprint.Stage) -> Bool {
        admin.isAdmin || previousReadingCleared(stage)
    }

    private func previousReadingCleared(_ stage: StarterSprint.Stage) -> Bool {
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
           let stage = sprint.stage, readingUnlocked(stage) {
            let sameStage = available.filter { $0.stage == stage }
            let next = sameStage.drop(while: { $0.id != sprint.id }).dropFirst().first ?? sameStage.first
            let nextStage = available.first { $0.stage?.rawValue == stage.rawValue + 1 }
            StarterSprintView(
                sprint: sprint,
                onClear: {
                    switch stage {
                    case .svo: svoStageCleared = true
                    case .addedInformation: addedInformationStageCleared = true
                    case .thoughts: thoughtsStageCleared = true
                    case .reasons: reasonsStageCleared = true
                    case .describing: describingStageCleared = true
                    case .purpose: purposeStageCleared = true
                    case .longSubject: longSubjectStageCleared = true
                    case .combined: combinedStageCleared = true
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
                        .background(CardSurface(cornerRadius: 12))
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
                    .background(CardSurface(cornerRadius: 12))
                    StudyButton("開始", highlighted: true, systemImage: "play", action: start)
                } else if let chunk = currentChunk {
                    Text("\(chunk.sentenceNumber) / \(lesson.sentences.count) 文")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(chunk.text)
                        .font(.title2.weight(.semibold))
                        .padding(20)
                        .frame(maxWidth: .infinity, minHeight: 144)
                        .background(CardSurface(cornerRadius: 16))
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
                    StudyButton(check.choices[index], highlighted: answer == index, tint: sky) { answer = index }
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
        let topic = session.sprint.topic
        return VStack(alignment: .leading, spacing: 12) {
            session.sprint.topic.titleText.font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(topic.instruction)
            VStack(alignment: .leading, spacing: 6) {
                Text(topic.example)
                    .font(.title3.weight(.semibold))
                Text(topic.exampleMeaning)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CardSurface(cornerRadius: 12))
            Text("1文ずつ意味を確認します。全\(session.sprint.questions.count)問中\(StarterSprint.passingScore)問以上でクリアです。")
            StudyButton("スプリントを始める", highlighted: true, systemImage: "play") { session.start() }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(session.passed ? "\(session.sprint.stage.map { "ステージ\($0.rawValue)" } ?? session.sprint.title) クリア" : "スプリント完了",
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
                case nil: "次のスプリントへ"
                default: "もう10問"
                }
                StudyButton(title, highlighted: !session.passed || onNextStage == nil, action: onContinue)
            } else {
                StudyButton("もう一度練習する", highlighted: true) {
                    session = StarterSprintSession(sprint: session.sprint)
                }
            }
            ResultAd()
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
                .background(CardSurface(cornerRadius: 16))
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
            .background(CardSurface(cornerRadius: 12))
            if !correct && session.knowsWords {
                Text(session.sprint.topic.hint)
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
}

struct StarterWritingSprintView: View {
    @AppStorage(StarterReviewQueue.storageKey) private var reviewData = Data()
    @State private var session: StarterWritingSprintSession
    @State private var hasStarted = false
    @State private var explanation: Sentence?
    let number: Int
    let today: TodayStepAction?
    let onClear: () -> Void
    let onContinue: (() -> Void)?
    let onNextStage: (() -> Void)?

    private var topic: StarterTopic { session.questions[0].topic }
    private var stage: StarterSprint.Stage? { session.questions[0].stage }

    init(questions: [StarterWritingQuestion], number: Int,
         today: TodayStepAction? = nil, onClear: @escaping () -> Void,
         onContinue: (() -> Void)?, onNextStage: (() -> Void)?) {
        _session = State(initialValue: StarterWritingSprintSession(questions: questions))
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
                        topic.titleText.font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(topic.writingInstruction)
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
                            isStarter: true, showsTranslation: question.showsJapanese,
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
            StarterWritingExplanation(sentence: sentence, topic: topic) { explanation = nil }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(session.passed ? "\(stage.map { "ステージ\($0.rawValue) 書く" } ?? "スプリント\(number)") クリア" : "スプリント完了",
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
            if session.passed, let stage, let onNextStage {
                StudyButton("ステージ\(stage.rawValue + 1)の「書く」へ", highlighted: true, action: onNextStage)
            }
            if let today {
                StudyButton(today.nextTitle, highlighted: true, action: today.onNext)
            } else {
                if let onContinue {
                    StudyButton(stage == nil ? "次のスプリントへ" : "「書く」をもう10問", highlighted: !session.passed || onNextStage == nil, action: onContinue)
                }
                StudyButton("同じスプリントをやり直す", highlighted: onContinue == nil) {
                    session = StarterWritingSprintSession(questions: session.questions)
                    hasStarted = false
                }
            }
            ResultAd()
        }
    }
}

struct StarterWritingExplanation: View {
    let sentence: Sentence
    let topic: StarterTopic
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(sentence.chunks.joined(separator: " / ")).font(.title3.bold())
                    Text(sentence.translation)
                    Text(topic.writingInstruction).foregroundStyle(.secondary)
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
                    .background(CardSurface(cornerRadius: 16))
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
                    stage.titleText.font(.headline)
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
                .background(CardSurface(cornerRadius: 12))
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
