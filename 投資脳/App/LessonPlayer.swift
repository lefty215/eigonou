import SwiftUI

struct LessonPlayer: View {
    let catalog: Curriculum
    @Binding var history: LearningHistory
    @Environment(\.dismiss) private var dismiss
    @State private var session: PracticeSession
    @AccessibilityFocusState private var questionFocused: Bool

    init(set: LessonSet, catalog: Curriculum, history: Binding<LearningHistory>) {
        self.catalog = catalog
        _history = history
        _session = State(initialValue: PracticeSession(lesson: set))
    }

    var body: some View {
        Board {
            if let result = session.result {
                results(result)
            } else {
                exercise
            }
        }
        .navigationTitle(session.lesson.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var exercise: some View {
        let question = session.question
        let isPractice = session.lesson.kind == .practice
        return VStack(alignment: .leading, spacing: 16) {
            ProgressView(value: Double(session.index + 1), total: Double(session.lesson.questions.count))
                .accessibilityLabel("問題の進み具合")
            Text("\(session.index + 1) / \(session.lesson.questions.count) 問")
                .font(.subheadline.monospacedDigit())
                .accessibilityFocused($questionFocused)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(question.conditions.prefix(session.visibleConditions).enumerated()), id: \.offset) { _, condition in
                    Text(condition)
                }
            }
            .lessonCard()
            if session.visibleConditions < question.conditions.count {
                Button("次の条件を見る") { session.revealCondition() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                Text(question.prompt).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                ForEach(Array(question.choices.enumerated()), id: \.offset) { index, choice in
                    choiceButton(choice, index: index, isPractice: isPractice)
                }
                if let picked = session.selection {
                    if isPractice {
                        AnswerExplanation(question: question, correct: picked == question.correctIndex, catalog: catalog)
                            .lessonCard()
                    }
                    Button(session.index + 1 == session.lesson.questions.count ? "結果を見る" : "次の問題") {
                        if let result = session.advance() {
                            history.add(result)
                        } else {
                            questionFocused = true
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
        }
        .id(session.index)
    }

    private func choiceButton(_ choice: String, index: Int, isPractice: Bool) -> some View {
        let chosen = session.selection == index
        let revealed = isPractice && session.selection != nil
        let isCorrect = revealed && index == session.question.correctIndex
        let icon = isCorrect ? "checkmark.circle.fill" : (chosen ? (revealed ? "xmark.circle.fill" : "largecircle.fill.circle") : "circle")
        return Button {
            session.choose(index)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(isCorrect ? Color.forest : (chosen && revealed ? .red : .secondary))
                    .accessibilityHidden(true)
                Text(choice).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(chosen || isCorrect ? Color.forest : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.selection != nil)
        .accessibilityValue(isCorrect ? "正解" : (chosen ? (revealed ? "選択、不正解" : "選択済み") : ""))
    }

    @ViewBuilder
    private func results(_ result: SessionResult) -> some View {
        let isCheck = result.kind == .assessment
        VStack(alignment: .leading, spacing: 10) {
            Text(isCheck ? "実力チェック完了" : (result.cleared ? "スプリントクリア" : "練習完了"))
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("\(result.correct) / \(result.answers.count) 正解")
                .font(.largeTitle.bold().monospacedDigit())
            if result.kind == .practice && session.lesson.stage != nil && !result.cleared {
                Text("10問中9問以上でクリア").foregroundStyle(.secondary)
            }
        }
        .lessonCard()

        if isCheck {
            let previous = history.checks.last { $0.id != result.id }
            VStack(alignment: .leading, spacing: 12) {
                Text("Stage別の結果").font(.headline)
                StageScores(result: result, prior: previous, catalog: catalog)
                if let suggested = result.suggestedStage(in: catalog), let next = catalog.practice(for: suggested.id).first {
                    nextLink("おすすめの練習  \(suggested.title)", set: next)
                }
            }
            .lessonCard()
        } else if let stage = session.lesson.stage {
            if result.cleared, let current = catalog.stages.firstIndex(where: { $0.id == stage }),
               let nextStage = catalog.stages.dropFirst(current + 1).first,
               let next = catalog.practice(for: nextStage.id).first {
                nextLink("次のStage  \(nextStage.title)", set: next)
            }
            Button("このスプリントをもう一度") { session = PracticeSession(lesson: session.lesson) }
                .buttonStyle(.bordered)
        }

        DisclosureGroup("問題と解説を振り返る") {
            ForEach(Array(zip(session.lesson.questions, result.answers)), id: \.0.id) { question, answer in
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(question.conditions.enumerated()), id: \.offset) { _, condition in
                        Text(condition).font(.subheadline)
                    }
                    Text(question.prompt).font(.headline)
                    AnswerExplanation(question: question, correct: answer.isCorrect, catalog: catalog)
                }
                .lessonCard()
                .padding(.top, 8)
            }
        }
        .lessonCard()
        Button("一覧に戻る") { dismiss() }.buttonStyle(.bordered)
    }

    private func nextLink(_ title: String, set: LessonSet) -> some View {
        NavigationLink {
            LessonPlayer(set: set, catalog: catalog, history: $history)
        } label: {
            Text(title)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

struct AnswerExplanation: View {
    let question: Question
    let correct: Bool
    let catalog: Curriculum

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(correct ? "正解" : "不正解", systemImage: correct ? "checkmark.circle.fill" : "xmark.circle")
                .font(.headline).foregroundStyle(correct ? Color.forest : .red)
            Text("正解  \(question.choices[question.correctIndex])").fontWeight(.semibold)
            Text(question.explanation)
            ForEach(catalog.sources.filter { question.sources.contains($0.id) }) { source in
                Link(source.title, destination: source.url).font(.footnote)
            }
        }
    }
}
