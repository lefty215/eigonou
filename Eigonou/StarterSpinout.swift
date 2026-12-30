import SwiftUI

/// クリアした、ステージに入らないスプリント（スピンアウトと、日本語なし）のID。
struct StarterClearedSprints: RawRepresentable {
    static let storageKey = "starterClearedExtraSprints"

    private var ids: Set<String> = []

    init() {}

    init?(rawValue: String) {
        ids = Set(rawValue.split(separator: ",").map(String.init))
    }

    var rawValue: String { ids.sorted().joined(separator: ",") }

    func contains(_ id: String) -> Bool { ids.contains(id) }
    func count(in sprints: [String]) -> Int { sprints.count(where: ids.contains) }
    mutating func insert(_ id: String) { ids.insert(id) }
}

enum StarterExtraSprint: Hashable {
    case reading(String)
    case writing(String)
}

struct StarterExtraSprintRow: View {
    let sprint: StarterExtraSprint
    let title: String
    let cleared: Bool

    var body: some View {
        NavigationLink(value: sprint) {
            HStack {
                Text(title).font(.body.weight(.semibold))
                if cleared {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel("クリア")
                }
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

/// スピンアウトの1シリーズ。段の順に並べ、段ごとに開閉する。どこからでも始められる。
struct StarterSpinoutView: View {
    /// 手動で開閉した段だけを記録する（例：「things-1+,things-3-」）。記録がない段は、まだ終えていない最初の段だけ開く。
    @AppStorage("starterSpinoutStepExpansion") private var stepExpansion = ""
    let series: StarterSpinout
    let cleared: StarterClearedSprints
    let readingUnlocked: Bool
    let writingUnlocked: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(series.description)
                ForEach(series.steps.indices, id: \.self) { index in
                    step(series.steps[index], at: index)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle(series.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ step: StarterSpinout.Step, at index: Int) -> some View {
        let expanded = isExpanded(index)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation { setExpanded(!expanded, at: index) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        step.topic.titleText.font(.title2.bold())
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.body.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    if !expanded {
                        Text("読む \(cleared.count(in: step.reading.map(\.id)))/\(step.reading.count)　書く \(cleared.count(in: step.writing.map(\.id)))/\(step.writing.count)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(expanded ? "開いています" : "閉じています")
            if expanded { content(step) }
        }
    }

    private func isExpanded(_ index: Int) -> Bool {
        let saved = stepExpansion.split(separator: ",")
        if saved.contains("\(series.id)-\(index + 1)+") { return true }
        if saved.contains("\(series.id)-\(index + 1)-") { return false }
        return index == series.steps.firstIndex { step in
            !(step.reading.map(\.id) + step.writing.map(\.id)).allSatisfy(cleared.contains)
        } ?? 0
    }

    private func setExpanded(_ expanded: Bool, at index: Int) {
        let key = "\(series.id)-\(index + 1)"
        let others = stepExpansion.split(separator: ",").filter { $0 != "\(key)+" && $0 != "\(key)-" }
        stepExpansion = (others + ["\(key)\(expanded ? "+" : "-")"]).joined(separator: ",")
    }

    @ViewBuilder
    private func content(_ step: StarterSpinout.Step) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(step.topic.example.replacingOccurrences(of: " / ", with: " ")).font(.headline)
            Text(step.topic.exampleMeaning)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        Text("読む").font(.subheadline.weight(.semibold))
        if readingUnlocked {
            ForEach(step.reading) { sprint in
                StarterExtraSprintRow(sprint: .reading(sprint.id), title: sprint.title, cleared: cleared.contains(sprint.id))
            }
        } else {
            lock("ステージ6の「読む」をクリアすると解放")
        }
        Text("書く").font(.subheadline.weight(.semibold))
        if writingUnlocked {
            ForEach(step.writing) { sprint in
                StarterExtraSprintRow(sprint: .writing(sprint.id), title: "スプリント\(sprint.number)",
                                      cleared: cleared.contains(sprint.id))
            }
        } else {
            lock("ステージ6の「書く」をクリアすると解放")
        }
    }

    private func lock(_ title: String) -> some View {
        Label(title, systemImage: "lock")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}
