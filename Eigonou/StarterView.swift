import SwiftUI

struct StarterView: View {
    let course: Result<[StarterLesson], Error>
    let sprints: Result<[StarterSprint], Error>
    @AppStorage("starterSVOStageCleared") private var svoStageCleared = false
    @AppStorage("starterAddedInformationStageCleared") private var addedInformationStageCleared = false
    @State private var path = NavigationPath()

    private struct SprintDestination: Hashable {
        let id: String
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    sprintSection(.svo, cleared: svoStageCleared)
                    sprintSection(.addedInformation, cleared: addedInformationStageCleared)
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
            .navigationTitle("Starter")
            .foregroundStyle(ink)
            .background(paper.ignoresSafeArea())
        }
    }

    private func sprintSection(_ stage: StarterSprint.Stage, cleared: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(stage.title).font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if cleared {
                    Label("クリア", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }
            Text(stage == .svo ? "「誰が・何をする・何に」を、英語の順番でつかむ。"
                 : "SVOでつかんだ意味に「どこで」か「いつ」を一つ足す。")
            if stage == .addedInformation && !svoStageCleared {
                Label("Stage 1をクリアすると解放", systemImage: "lock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if case .success(let available) = sprints {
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
        }
    }

    @ViewBuilder
    private func sprintDestination(_ destination: SprintDestination) -> some View {
        if case .success(let available) = sprints,
           let sprint = available.first(where: { $0.id == destination.id }),
           sprint.stage == .svo || svoStageCleared {
            let sameStage = available.filter { $0.stage == sprint.stage }
            let next = sameStage.drop(while: { $0.id != sprint.id }).dropFirst().first ?? sameStage.first
            let nextStage = available.first { $0.stage.rawValue == sprint.stage.rawValue + 1 }
            StarterSprintView(
                sprint: sprint,
                onClear: {
                    switch sprint.stage {
                    case .svo: svoStageCleared = true
                    case .addedInformation: addedInformationStageCleared = true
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
                    StudyButton("Starterに戻る", highlighted: true, action: onDone)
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

private struct StarterSprintView: View {
    @State private var session: StarterSprintSession
    let onClear: () -> Void
    let onContinue: (() -> Void)?
    let onNextStage: (() -> Void)?

    init(sprint: StarterSprint, onClear: @escaping () -> Void,
         onContinue: (() -> Void)?, onNextStage: (() -> Void)?) {
        _session = State(initialValue: StarterSprintSession(sprint: sprint))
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
                    case .reading: reading
                    case .check: comprehensionCheck
                    case .feedback: feedback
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
            }
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle(session.sprint.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var introduction: some View {
        let isSVO = session.sprint.stage == .svo

        return VStack(alignment: .leading, spacing: 12) {
            Text(session.sprint.stage.title).font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(isSVO ? "「誰が → 何をする → 何を・誰に」の順に意味を受け取ります。"
                 : "誰が何をしたかを頭に残して、最後の「どこで」か「いつ」を足します。")
            VStack(alignment: .leading, spacing: 6) {
                Text(isSVO ? "I / read / the book." : "I / found / my keys / under the bed.")
                    .font(.title3.weight(.semibold))
                Text(isSVO ? "私が → 読む → その本を" : "鍵を見つけた → ベッドの下で")
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            Text("1文ずつ意味を確認します。全\(session.sprint.questions.count)問中\(StarterSprint.passingScore)問以上でクリアです。")
            StudyButton("スプリントを始める", highlighted: true, systemImage: "play") { session.start() }
        }
    }

    private var progress: some View {
        Text("\(session.questionIndex + 1) / \(session.sprint.questions.count) 問")
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private var reading: some View {
        VStack(alignment: .leading, spacing: 12) {
            progress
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
            progress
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
            progress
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
                Text(session.sprint.stage == .svo
                     ? "最初のチャンクが誰を表しているかを押さえて、動作と対象を続けてみましょう。"
                     : "誰が何をしたかを頭に残し、最後のチャンクが場所と時間のどちらを表すか考えてみましょう。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if correct && !session.understoodMeaning {
                Text("自信がないと感じた文でも、質問には正解できました。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            StudyButton(session.questionIndex + 1 == session.sprint.questions.count ? "結果を見る" : "次の問題へ",
                        highlighted: true) { session.advanceQuestion() }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(session.passed ? "Stage \(session.sprint.stage.rawValue) クリア" : "スプリント完了",
                  systemImage: session.passed ? "checkmark.circle.fill" : "flag")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("\(session.score) / \(session.sprint.questions.count)問正解")
                .font(.title2.monospacedDigit())
            if session.passed, let onNextStage {
                StudyButton("次のステージへ", highlighted: true, action: onNextStage)
            } else if !session.passed {
                Text("クリアには\(StarterSprint.passingScore)問以上の正解が必要です。")
                    .foregroundStyle(.secondary)
            }
            if let onContinue {
                StudyButton(session.sprint.stage == .svo ? "SVOをもう10問" : "場所・時間をもう10問",
                            highlighted: !session.passed || onNextStage == nil, action: onContinue)
            } else {
                StudyButton("もう一度練習する", highlighted: true) {
                    session = StarterSprintSession(sprint: session.sprint)
                }
            }
        }
    }
}
