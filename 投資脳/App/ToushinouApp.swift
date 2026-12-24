import SwiftUI

@main
struct ToushinouApp: App {
    private let curriculum = Curriculum.load()
    @State private var history = LearningHistory(file: FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
    ).first?.appendingPathComponent("Toushinou/progress.json"))

    var body: some Scene {
        WindowGroup {
            switch curriculum {
            case .success(let catalog):
                LearningHome(catalog: catalog, history: $history)
                    .tint(.forest)
            case .failure:
                ContentUnavailableView("教材を読み込めません", systemImage: "book.closed")
            }
        }
    }
}

extension Color {
    static let forest = Color(red: 0.06, green: 0.35, blue: 0.26)
    static let paper = Color(uiColor: .systemGroupedBackground)
}

extension View {
    func lessonCard() -> some View {
        self.padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct Board<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .frame(maxWidth: 620)
                .padding(18)
                .frame(maxWidth: .infinity)
        }
        .background(Color.paper.ignoresSafeArea())
    }
}

struct LearningHome: View {
    let catalog: Curriculum
    @Binding var history: LearningHistory

    var body: some View {
        TabView {
            NavigationStack { learn }
                .tabItem { Label("学ぶ", systemImage: "book") }
            NavigationStack { checks }
                .tabItem { Label("実力チェック", systemImage: "target") }
            NavigationStack { records }
                .tabItem { Label("記録", systemImage: "chart.bar.xaxis") }
        }
    }

    private var learn: some View {
        Board {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "chart.line.uptrend.xyaxis").font(.title)
                    .accessibilityHidden(true)
                Text("数字を読み、\n判断を組み立てる。").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("架空のケースで、投資の考え方を練習。")
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .background(Color.forest.gradient, in: RoundedRectangle(cornerRadius: 22))
            ForEach(Array(catalog.stages.enumerated()), id: \.element.id) { offset, stage in
                VStack(alignment: .leading, spacing: 10) {
                    Label("Stage \(offset + 1)  \(stage.title)", systemImage: stage.icon)
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    Text(stage.summary).font(.subheadline).foregroundStyle(.secondary)
                    ForEach(catalog.practice(for: stage.id)) { set in
                        destination(set, subtitle: history.isCleared(set) ? "クリア済み" : "\(set.questions.count)問")
                    }
                }
                .lessonCard()
            }
        }
        .navigationTitle("投資脳")
    }

    private var checks: some View {
        Board {
            Text("各Stageを2問ずつ。完了すると前回との差と、次に練習するStageを確認できます。")
            if let next = history.nextCheck(in: catalog) {
                destination(next, subtitle: "初見 \(next.questions.count)問")
                    .lessonCard()
            } else {
                Label("同梱の実力チェックをすべて完了しました", systemImage: "checkmark.circle")
                    .lessonCard()
            }
            if let latest = history.checks.last {
                let prior = history.checks.dropLast().last
                performance(latest, prior: prior)
            }
        }
        .navigationTitle("実力チェック")
    }

    private var records: some View {
        Board {
            if history.saveFailed {
                Label("学習履歴を端末に保存できません", systemImage: "exclamationmark.triangle")
            }
            let missed = history.missedQuestions(in: catalog)
            if !missed.isEmpty {
                let review = LessonSet(id: "review", kind: .practice, title: "間違えた問題", stage: nil, questions: missed)
                destination(review, subtitle: "\(missed.count)問").lessonCard()
            }
            if history.results.isEmpty {
                ContentUnavailableView("学習履歴はまだありません", systemImage: "chart.bar.xaxis")
            } else {
                Text("最近の学習").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(history.results.suffix(20).reversed())) { result in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(catalog.lesson(result.lessonID)?.title ?? "間違えた問題").font(.headline)
                        HStack {
                            Text(result.date.formatted(date: .abbreviated, time: .shortened))
                            Spacer()
                            Text("\(result.correct) / \(result.answers.count) 正解").monospacedDigit()
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .lessonCard()
                }
            }
        }
        .navigationTitle("記録")
    }

    private func destination(_ set: LessonSet, subtitle: String) -> some View {
        NavigationLink {
            LessonPlayer(set: set, catalog: catalog, history: $history)
        } label: {
            HStack {
                Text(set.title).fontWeight(.semibold)
                Spacer()
                Text(subtitle).font(.subheadline)
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    private func performance(_ result: SessionResult, prior: SessionResult?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("前回の結果").font(.headline)
            StageScores(result: result, prior: prior, catalog: catalog)
        }
        .lessonCard()
    }
}

struct StageScores: View {
    let result: SessionResult
    let prior: SessionResult?
    let catalog: Curriculum

    var body: some View {
        ForEach(catalog.stages) { stage in
            if let score = result.accuracy(for: stage.id) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(stage.title)
                        Spacer()
                        Text(score.formatted(.percent)).monospacedDigit()
                    }
                    ProgressView(value: score)
                        .accessibilityLabel(stage.title)
                    if let previous = prior?.accuracy(for: stage.id) {
                        let delta = Int(((score - previous) * 100).rounded())
                        Text(delta == 0 ? "前回と同じ" : "前回比 \(delta > 0 ? "+" : "")\(delta)ポイント")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
