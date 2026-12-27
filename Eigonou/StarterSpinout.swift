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

/// スピンアウトの1シリーズ。段の順に並べるが、どこからでも始められる。
struct StarterSpinoutView: View {
    let series: StarterSpinout
    let cleared: StarterClearedSprints
    let readingUnlocked: Bool
    let writingUnlocked: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(series.description)
                ForEach(series.steps.indices, id: \.self) { index in
                    step(series.steps[index])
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

    private func step(_ step: StarterSpinout.Step) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            step.topic.titleText.font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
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
    }

    private func lock(_ title: String) -> some View {
        Label(title, systemImage: "lock")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}
