import SwiftUI

enum SubjectSelection: String, CaseIterable, Identifiable {
    case inanimate, it, there, gerund, mixed

    var id: Self { self }
    var kind: SubjectKind? { SubjectKind(rawValue: rawValue) }

    var title: String {
        switch self {
        case .inanimate: "Inanimate"
        case .it: "It"
        case .there: "There"
        case .gerund: "Gerund"
        case .mixed: "Mixed"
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

    func questions(in questions: [SubjectQuestion]) -> [SubjectQuestion] {
        guard let kind else { return questions }
        return questions.filter { $0.kind == kind }
    }
}

struct SubjectTrainingMenu: View {
    let questions: [SubjectQuestion]
    @State private var selection: SubjectSelection = .mixed
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10),
                            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        VStack(alignment: .leading, spacing: 17) {
            VStack(alignment: .leading, spacing: 5) {
                Text("主語トレーニング").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("英文の起点となる主語を瞬時に選ぶ").font(.subheadline)
            }
            if questions.isEmpty {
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
                        .disabled(item.questions(in: questions).isEmpty)
                    }
                }
                NavigationLink(value: selection) {
                    Label("主語を選ぶ", systemImage: "play.circle")
                        .font(.headline)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(yellow, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(selection.questions(in: questions).isEmpty)
            }
        }
    }
}

struct SubjectPracticeView: View {
    let questions: [SubjectQuestion]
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
        deck = questions.shuffled()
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
