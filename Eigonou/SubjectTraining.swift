import SwiftUI

/// 主語トレーニングの1回の出題数。
private let subjectSessionSize = 10

enum SubjectSelection: String, CaseIterable, Identifiable {
    case inanimate, it, there, gerund, mixed

    var id: Self { self }
    var kind: SubjectKind? { SubjectKind(rawValue: rawValue) }

    var title: String {
        switch self {
        case .inanimate: "人以外が主語"
        case .it: "Itで始める"
        case .there: "Thereで始める"
        case .gerund: "動作が主語"
        case .mixed: "まぜて練習"
        }
    }

    var subtitle: String {
        switch self {
        case .inanimate: "無生物主語"
        case .it: "形式主語"
        case .there: "存在構文"
        case .gerund: "動名詞主語"
        case .mixed: "すべて"
        }
    }

    var icon: String {
        switch self {
        case .inanimate: "square.fill"
        case .it: "circle.circle"
        case .there: "mappin.circle"
        case .gerund: "figure.walk"
        case .mixed: "shuffle"
        }
    }

    func isAvailable(in questions: [SubjectQuestion]) -> Bool {
        questions.contains { kind == nil || $0.kind == kind }
    }

    func practiceDeck(from questions: [SubjectQuestion]) -> [SubjectQuestion] {
        guard let kind else { return Array(questions.shuffled().prefix(subjectSessionSize)) }
        let focus = questions.filter { $0.kind == kind }.shuffled()
        let contrast = questions.filter { $0.kind != kind }.shuffled()
        let contrastSelection = contrast.prefix(subjectSessionSize - min(6, focus.count))
        return (focus.prefix(subjectSessionSize - contrastSelection.count) + contrastSelection).shuffled()
    }
}

enum SubjectPerspectiveFormat: String, CaseIterable, Identifiable {
    case multiple = "すべて選ぶ"
    case recall = "自分で考える"

    var id: Self { self }

    var instruction: String {
        switch self {
        case .multiple: "同じ意味を自然に伝えられる主語をすべて選ぶ"
        case .recall: "同じ意味を伝えられる主語を考え、思いついた数を答える"
        }
    }
}

struct SubjectTrainingMenu: View {
    let questions: [SubjectQuestion]
    let perspectiveQuestionCount: Int
    @State private var selection: SubjectSelection = .mixed
    @State private var format: SubjectPerspectiveFormat?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10),
                            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        VStack(alignment: .leading, spacing: 17) {
            VStack(alignment: .leading, spacing: 5) {
                Text("主語トレーニング").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(format?.instruction ?? "英文の起点となる主語を瞬時に選ぶ").font(.subheadline)
            }
            if dynamicTypeSize.isAccessibilitySize {
                formatPicker.pickerStyle(.menu)
            } else {
                formatPicker.pickerStyle(.segmented)
            }
            if let format {
                if perspectiveQuestionCount == 0 {
                    ContentUnavailableView("問題を読み込めませんでした", systemImage: "exclamationmark.triangle")
                } else {
                    NavigationLink(value: format) {
                        Label("\(min(subjectSessionSize, perspectiveQuestionCount))問で練習", systemImage: "play.circle")
                            .font(.headline)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(yellow, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            } else if questions.isEmpty {
                ContentUnavailableView("問題を読み込めませんでした", systemImage: "exclamationmark.triangle")
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(SubjectSelection.allCases) { item in
                        Button {
                            selection = item
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: item.icon).accessibilityHidden(true)
                                Text(item.title).font(.headline)
                                Text(item.subtitle).font(.subheadline)
                            }
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 94)
                            .background(selection == item ? yellow : .white, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == item ? .isSelected : [])
                        .disabled(!item.isAvailable(in: questions))
                    }
                }
                if selection.kind != nil {
                    Text("選んだ型を中心に、他の型も出題します。")
                        .font(.subheadline)
                }
                NavigationLink(value: selection) {
                    Label("主語を選ぶ", systemImage: "play.circle")
                        .font(.headline)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(yellow, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(!selection.isAvailable(in: questions))
            }
        }
    }

    private var formatPicker: some View {
        Picker("練習形式", selection: $format) {
            Text("1つ選ぶ").tag(nil as SubjectPerspectiveFormat?)
            ForEach(SubjectPerspectiveFormat.allCases) { item in
                Text(item.rawValue).tag(Optional(item))
            }
        }
    }
}

struct SubjectPracticeView: View {
    let questions: [SubjectQuestion]
    let selection: SubjectSelection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var deck: [SubjectQuestion] = []
    @State private var index = 0
    @State private var choiceOrder: [Int] = []
    @State private var showsHint = false
    @State private var attempt: SubjectAttempt?
    @State private var saveFailed = false
    @State private var correctCount = 0
    @State private var questionStartedAt: ContinuousClock.Instant?
    @State private var activeDuration: Duration = .zero

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if deck.indices.contains(index) {
                    questionPanel(deck[index])
                } else if !deck.isEmpty {
                    Text("練習完了").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text("\(deck.count)問中\(correctCount)問正解")
                    StudyButton("もう一度練習", highlighted: true, action: start)
                    StudyButton("練習の選択に戻る") { dismiss() }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("主語トレーニング")
        .navigationBarTitleDisplayMode(.inline)
        .task { if deck.isEmpty { start() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                resumeTimer()
            } else {
                pauseTimer()
            }
        }
    }

    private func questionPanel(_ question: SubjectQuestion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(index + 1) / \(deck.count)").font(.subheadline.monospacedDigit())
            HStack(alignment: .top, spacing: 10) {
                Text(question.prompt)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    showsHint.toggle()
                } label: {
                    Image(systemName: showsHint ? "lightbulb.fill" : "lightbulb")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .background(showsHint ? yellow : .white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsHint ? "ヒントを隠す" : "ヒントを表示")
            }
            if showsHint {
                Text(question.cue).font(.subheadline)
            }
            ForEach(choiceOrder, id: \.self) { choice in
                let correct = attempt != nil && choice == question.correctAnswer
                let incorrect = attempt?.selectedAnswer == choice && !correct
                Button {
                    answer(question, choice: choice)
                } label: {
                    HStack {
                        Text(question.choices[choice]).font(.headline)
                        Spacer()
                        if correct || incorrect {
                            Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(correct ? Color.green : .red)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(12)
                    .frame(minHeight: 48)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityValue(correct ? "正解" : incorrect ? "選んだ不正解" : "")
                .disabled(attempt != nil)
            }
            if let attempt {
                VStack(alignment: .leading, spacing: 8) {
                    Text(attempt.isCorrect ? "正解" : "不正解").font(.headline)
                    Text(question.sentence).font(.title3.bold())
                    Text(question.explanation).font(.subheadline)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                if saveFailed {
                    Text("回答の記録を保存できませんでした。").font(.subheadline)
                    Button("保存を再試行") { save(attempt) }.buttonStyle(.bordered)
                }
                Button {
                    index += 1
                    prepareQuestion()
                } label: {
                    Text(index == deck.count - 1 ? "結果を見る" : "次の問題")
                        .font(.headline)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(yellow, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(saveFailed)
            }
        }
    }

    private func start() {
        deck = selection.practiceDeck(from: questions)
        index = 0
        correctCount = 0
        prepareQuestion()
    }

    private func prepareQuestion() {
        attempt = nil
        showsHint = false
        questionStartedAt = nil
        activeDuration = .zero
        guard deck.indices.contains(index) else { return }
        choiceOrder = deck[index].choices.indices.shuffled()
        if scenePhase == .active { resumeTimer() }
    }

    private func resumeTimer() {
        guard deck.indices.contains(index), attempt == nil, questionStartedAt == nil else { return }
        questionStartedAt = .now
    }

    private func pauseTimer() {
        guard let questionStartedAt else { return }
        activeDuration += questionStartedAt.duration(to: .now)
        self.questionStartedAt = nil
    }

    private func answer(_ question: SubjectQuestion, choice: Int) {
        guard attempt == nil else { return }
        pauseTimer()
        let elapsed = activeDuration.components
        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        let result = SubjectAttempt(id: UUID(), questionID: question.id, kind: question.kind,
                                    selectedAnswer: choice, isCorrect: choice == question.correctAnswer,
                                    answeredAt: .now, responseSeconds: seconds)
        attempt = result
        if result.isCorrect { correctCount += 1 }
        save(result)
    }

    private func save(_ attempt: SubjectAttempt) {
        do {
            try TrainingHistoryRepository().save(attempt)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}

struct SubjectPerspectivePracticeView: View {
    let questions: [SubjectPerspectiveQuestion]
    let format: SubjectPerspectiveFormat
    @Environment(\.dismiss) private var dismiss
    @State private var deck: [SubjectPerspectiveQuestion] = []
    @State private var index = 0
    @State private var options: [SubjectPerspectiveQuestion.Option] = []
    @State private var selectedIDs: Set<String> = []
    @State private var thoughtCount = 0
    @State private var submitted = false
    @State private var total = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if deck.indices.contains(index) {
                    questionPanel(deck[index])
                } else if !deck.isEmpty {
                    Text("練習完了").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    if format == .multiple {
                        Text("全問 \(deck.count) 問中、選び漏れ・誤選択なし \(total) 問")
                    } else {
                        Text("\(deck.count)問で思いついた主語は計\(total)個")
                    }
                    StudyButton("もう一度練習", highlighted: true, action: start)
                    StudyButton("練習の選択に戻る") { dismiss() }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle(format.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .task { if deck.isEmpty { start() } }
    }

    private func questionPanel(_ question: SubjectPerspectiveQuestion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(index + 1) / \(deck.count)").font(.subheadline.monospacedDigit())
            Text(format.instruction).font(.subheadline)
            Text(question.prompt).font(.title2.bold()).accessibilityAddTraits(.isHeader)

            if format == .multiple {
                ForEach(options) { option in
                    optionRow(option)
                }
            } else if !submitted {
                Stepper(value: $thoughtCount, in: 0...99) {
                    Text("思いついた主語 \(thoughtCount)個")
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 12)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
            }

            if submitted {
                if format == .recall {
                    Text("思いついた主語 \(thoughtCount)個").font(.subheadline)
                    Text("言い方の例").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(question.examples) { example in
                        if let sentence = example.sentence {
                            Text(sentence)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                } else {
                    Text(selectedIDs == question.correctOptionIDs ? "すべて正解" : "完成英文で答え合わせ")
                        .font(.headline)
                }
                StudyButton(index == deck.count - 1 ? "結果を見る" : "次の問題", highlighted: true) {
                    index += 1
                    prepareQuestion()
                }
            } else {
                StudyButton(format == .multiple ? "答え合わせ" : "言い方の例を見る", highlighted: true) {
                    submitted = true
                    switch format {
                    case .multiple:
                        if selectedIDs == question.correctOptionIDs { total += 1 }
                    case .recall:
                        total += thoughtCount
                    }
                }
                .disabled(format == .multiple && selectedIDs.isEmpty)
            }
        }
    }

    @ViewBuilder
    private func optionRow(_ option: SubjectPerspectiveQuestion.Option) -> some View {
        let isSelected = selectedIDs.contains(option.id)
        if submitted {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(option.subject).font(.headline)
                    Spacer()
                    if option.sentence != nil {
                        Text(isSelected ? "正解" : "選び漏れ").font(.subheadline)
                    } else if isSelected {
                        Text("誤選択").font(.subheadline)
                    }
                }
                if let sentence = option.sentence {
                    Text(sentence).font(.subheadline)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
        } else {
            Button {
                if isSelected {
                    selectedIDs.remove(option.id)
                } else {
                    selectedIDs.insert(option.id)
                }
            } label: {
                HStack {
                    Text(option.subject).font(.headline)
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .accessibilityHidden(true)
                }
                .padding(12)
                .frame(minHeight: 48)
                .background(isSelected ? yellow : .white, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private func start() {
        deck = Array(questions.shuffled().prefix(subjectSessionSize))
        index = 0
        total = 0
        prepareQuestion()
    }

    private func prepareQuestion() {
        options = deck.indices.contains(index) ? deck[index].options.shuffled() : []
        selectedIDs = []
        thoughtCount = 0
        submitted = false
    }
}
