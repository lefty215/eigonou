import SwiftUI

enum AppendLevel: String, CaseIterable, Hashable {
    case basic = "基本"
    case advanced = "上級"

    var summary: String {
        switch self {
        case .basic: "短い文に、続きを2回足す"
        case .advanced: "短い文に、続きを4〜5回足して長い文にする"
        }
    }

    /// 1回の練習で出す文の数。
    var sentenceCount: Int {
        switch self {
        case .basic: 10
        case .advanced: 5
        }
    }
}

/// 後乗せトレーニングの問題。短い文に続きを足していく。
struct AppendQuestion: Decodable, Identifiable {
    /// 足す言葉の種類。基本は、文の中でいちばん長い続きに合わせる。
    enum Kind: String, Decodable, CaseIterable {
        case noun, ing, clause, advanced, similar
    }

    struct Step: Decodable {
        let cue: String
        let answer: String
        let wrong: String
        /// 間違えたときに出す似た例を探す鍵。
        let group: String
    }

    let id: String
    let kind: Kind
    let core: String
    let steps: [Step]
}

struct AppendMaterial: Decodable {
    let sentences: [AppendQuestion]
    let advanced: [AppendQuestion]
    /// 間違えたあとに続けて出す、1回だけ足す文。
    let similar: [AppendQuestion]

    static func load(bundle: Bundle = .main) throws -> AppendMaterial {
        guard let url = bundle.url(forResource: "append-questions", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let material = try JSONDecoder().decode(AppendMaterial.self, from: Data(contentsOf: url))
        let all = material.sentences + material.advanced + material.similar
        guard !material.sentences.isEmpty, !material.advanced.isEmpty, Set(all.map(\.id)).count == all.count,
              all.allSatisfy({ question in
                  !question.core.isEmpty && !question.steps.isEmpty
                      && question.steps.allSatisfy { !$0.cue.isEmpty && !$0.answer.isEmpty && $0.answer != $0.wrong }
              }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return material
    }

    /// 1回分の文。基本は短い名詞から始め、だんだん長い続きにする。上級も短い文から出す。
    func practiceDeck(_ level: AppendLevel) -> [AppendQuestion] {
        switch level {
        case .basic:
            let counts: [(kind: AppendQuestion.Kind, count: Int)] = [(.noun, 4), (.ing, 3), (.clause, 3)]
            return counts.flatMap { item in
                Self.pick(item.count, from: sentences.filter { $0.kind == item.kind })
            }
        case .advanced:
            return Self.pick(level.sentenceCount, from: advanced)
        }
    }

    private static func pick(_ count: Int, from questions: [AppendQuestion]) -> [AppendQuestion] {
        questions.shuffled().prefix(count).sorted { addedLength($0) < addedLength($1) }
    }

    func similarQuestions(to group: String) -> [AppendQuestion] {
        Array(similar.filter { $0.steps[0].group == group }.shuffled().prefix(2))
    }

    private static func addedLength(_ question: AppendQuestion) -> Int {
        question.steps.reduce(0) { $0 + $1.answer.count }
    }
}

struct AppendTrainingMenu: View {
    let isAvailable: Bool
    @State private var level: AppendLevel = .basic

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            VStack(alignment: .leading, spacing: 5) {
                Text("後乗せトレーニング").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(level.summary).font(.subheadline)
            }
            Picker("難しさ", selection: $level) {
                ForEach(AppendLevel.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if isAvailable {
                NavigationLink(value: level) {
                    Label("\(level.sentenceCount)文で練習", systemImage: "play.circle")
                        .font(.headline)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(yellow, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            } else {
                ContentUnavailableView("問題を読み込めませんでした", systemImage: "exclamationmark.triangle")
            }
        }
    }
}

struct AppendPracticeView: View {
    let material: AppendMaterial
    let level: AppendLevel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var queue: [AppendQuestion] = []
    @State private var stepIndex = 0
    @State private var choices: [String] = []
    @State private var picked: String?
    @State private var usedGroups: Set<String> = []
    @State private var pendingSimilar: [AppendQuestion] = []
    @State private var answeredCount = 0
    @State private var correctCount = 0
    @State private var startedAt: ContinuousClock.Instant?
    @State private var activeDuration: Duration = .zero
    @State private var isFinished = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if isFinished {
                    Text("\(answeredCount)問を\(max(1, activeDuration.components.seconds))秒で捌きました")
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("一度で正解：\(correctCount)問").font(.title3)
                    StudyButton("もう一度", highlighted: true, action: start)
                    StudyButton("練習の選択に戻る") { dismiss() }
                } else if let question = queue.first {
                    questionPanel(question, step: question.steps[stepIndex])
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("後乗せ・\(level.rawValue)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if queue.isEmpty && !isFinished { start() } }
        // 選ぶたびに少し待って、自動で次へ進む。画面を閉じると止まる。
        .task(id: answeredCount) {
            guard let picked, let question = queue.first else { return }
            let isLast = stepIndex == question.steps.count - 1
            let wait = picked != question.steps[stepIndex].answer ? 1600 : isLast ? 900 : 550
            guard (try? await Task.sleep(for: .milliseconds(wait))) != nil else { return }
            advance()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { resumeTimer() } else { pauseTimer() }
        }
    }

    private func questionPanel(_ question: AppendQuestion, step: AppendQuestion.Step) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(answeredCount)問")
                Spacer()
                Text("残り \(queue.count)文")
            }
            .font(.subheadline.monospacedDigit())
            sentenceText(question)
                .font(.title.bold())
                .frame(maxWidth: .infinity, minHeight: level == .basic ? 124 : 210, alignment: .topLeading)
                .accessibilityAddTraits(.isHeader)
            Text("＋ \(step.cue)").font(.title3)
            ForEach(choices, id: \.self) { choice in
                choiceButton(choice, step: step)
            }
            if question.steps.count == 1 {
                Text("似た例").font(.footnote).opacity(0.72)
            }
        }
    }

    /// 芯の文と、ここまでに足した続き。今足した部分だけ色を変える。
    private func sentenceText(_ question: AppendQuestion) -> Text {
        let added = question.steps.prefix(stepIndex).reduce(question.core) { $0 + " " + $1.answer }
        guard picked != nil else { return Text(added) }
        let last = Text(" " + question.steps[stepIndex].answer).foregroundStyle(appendedColor)
        return Text("\(Text(added))\(last)\(stepIndex == question.steps.count - 1 ? "." : "")")
    }

    private func choiceButton(_ choice: String, step: AppendQuestion.Step) -> some View {
        let correct = picked != nil && choice == step.answer
        let incorrect = picked == choice && !correct
        return Button {
            answer(choice, step: step)
        } label: {
            HStack {
                Text(choice).font(.title3.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer()
                if correct || incorrect {
                    Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(correct ? Color.green : .red)
                        .accessibilityHidden(true)
                }
            }
            .padding(16)
            .frame(minHeight: 60)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(correct ? Color.green : incorrect ? .red : muted, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(correct ? "正解" : incorrect ? "選んだ不正解" : "")
        .allowsHitTesting(picked == nil)
    }

    private func start() {
        queue = material.practiceDeck(level)
        stepIndex = 0
        usedGroups = []
        pendingSimilar = []
        answeredCount = 0
        correctCount = 0
        activeDuration = .zero
        startedAt = nil
        isFinished = false
        prepareStep()
        if scenePhase == .active { resumeTimer() }
    }

    private func prepareStep() {
        picked = nil
        guard let question = queue.first else { return }
        let step = question.steps[stepIndex]
        choices = [step.answer, step.wrong].shuffled()
    }

    private func answer(_ choice: String, step: AppendQuestion.Step) {
        guard picked == nil, let question = queue.first else { return }
        picked = choice
        answeredCount += 1
        if choice == step.answer {
            correctCount += 1
        } else if question.steps.count > 1, usedGroups.insert(step.group).inserted {
            pendingSimilar += material.similarQuestions(to: step.group)
        }
    }

    private func advance() {
        guard let question = queue.first, picked != nil else { return }
        if stepIndex < question.steps.count - 1 {
            stepIndex += 1
        } else {
            queue = pendingSimilar + queue.dropFirst()
            pendingSimilar = []
            stepIndex = 0
        }
        if queue.isEmpty {
            picked = nil
            pauseTimer()
            isFinished = true
        } else {
            prepareStep()
        }
    }

    /// アプリが前面にある間だけ時間を数える。
    private func resumeTimer() {
        guard !isFinished, !queue.isEmpty, startedAt == nil else { return }
        startedAt = .now
    }

    private func pauseTimer() {
        guard let startedAt else { return }
        activeDuration += startedAt.duration(to: .now)
        self.startedAt = nil
    }
}

private let appendedColor = Color(red: 0.57, green: 0.34, blue: 0)
