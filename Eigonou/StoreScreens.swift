#if DEBUG
import SwiftUI

/// ストアのスクリーンショット用に残してある、前の案内の6枚。利用者には出ない（リリース用のビルドには入らない）。
/// Xcode の Arguments か simctl で `-storeScreen 1`〜`-storeScreen 6` を渡して起動すると、その1枚から始まる。
struct StoreScreensView: View {
    private enum Page: Int, CaseIterable {
        case pain, notice, reason, read, write, level
    }

    /// 起動時の引数で頼まれたときだけ出す。
    static var isRequested: Bool { requestedPage != nil }

    private static var requestedPage: Page? {
        Page(rawValue: UserDefaults.standard.integer(forKey: "storeScreen") - 1)
    }

    let onFinish: () -> Void
    @State private var page = Self.requestedPage ?? .pain

    var body: some View {
        VStack(spacing: 0) {
            OnboardingHeader(index: page.rawValue, count: Page.allCases.count, hidesSkip: page == .level,
                             onBack: { move(to: page.rawValue - 1) }, onSkip: onFinish)
            Group {
                switch page {
                case .pain: PainPage(onNext: next)
                case .notice: NoticePage(onNext: next)
                case .reason: ReasonPage(onNext: next)
                case .read: ReadPage(onNext: next)
                case .write: WritePage(onNext: next)
                case .level: LevelPage(onToday: onFinish, onHome: onFinish)
                }
            }
            .transition(.opacity)
        }
        .foregroundStyle(ink)
        .tint(ink)
        .background(paper.ignoresSafeArea())
    }

    private func next() { move(to: page.rawValue + 1) }

    private func move(to index: Int) {
        guard let target = Page(rawValue: index) else { return }
        withAnimation(.easeInOut(duration: 0.35)) { page = target }
    }
}

private struct Headline: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title.weight(.heavy))
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    /// 深緑の黒板。
    func boardCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .foregroundStyle(.white)
            .background(board, in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 1 痛み

private struct PainPage: View {
    let onNext: () -> Void
    @State private var shown = false
    private let pains: [(text: String, color: Color)] = [
        ("話せない、", sky), ("読めない、", pink), ("聞けない、", mint), ("書けない。", lemon),
    ]

    var body: some View {
        OnboardingPage {
            VStack(alignment: .leading, spacing: 14) {
                Text("何年も、英語を勉強してきた。")
                Text("単語も覚えた。文法も習った。")
                Text("それなのに、").padding(.top, 14)
            }
            .font(.title3.weight(.semibold))
            .padding(.top, 28)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(pains.indices, id: \.self) { index in
                    Text(pains[index].text)
                        .font(.largeTitle.weight(.heavy))
                        .background(alignment: .bottom) {
                            pains[index].color.frame(height: 15)
                        }
                        .opacity(shown ? 1 : 0)
                        .animation(.easeInOut(duration: 0.8).delay(0.5 + Double(index) * 0.6), value: shown)
                }
            }
            .accessibilityElement(children: .combine)
        } buttons: {
            StudyButton("次へ", highlighted: true, action: onNext)
        }
        .onAppear { shown = true }
    }
}

// MARK: - 2 気づき

private struct NoticePage: View {
    let onNext: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var englishSize = 32.0
    @State private var added = false

    var body: some View {
        OnboardingPage {
            Headline("ちょっと、\nこの英文を見てください。")
            Button(action: add) {
                VStack(alignment: .leading, spacing: 20) {
                    WordRow(horizontalSpacing: 9, verticalSpacing: 6) {
                        Text("I have a pen")
                        Text("my father brought")
                            .foregroundStyle(lemon)
                            .offset(x: added || reduceMotion ? 0 : 46)
                            .opacity(added ? 1 : 0)
                            .accessibilityHidden(!added)
                    }
                    .font(.system(size: englishSize, weight: .bold, design: .rounded))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("私はペンを持っている。")
                        Text("私の父が持ってきた。")
                            .foregroundStyle(lemon)
                            .opacity(added ? 1 : 0)
                            .accessibilityHidden(!added)
                    }
                    .font(.body.weight(.medium))
                }
                .boardCard()
                .overlay(alignment: .bottomTrailing) {
                    Label("押してみてください", systemImage: "hand.tap")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(16)
                        .opacity(added ? 0 : 1)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!added)
            .accessibilityHint(added ? "" : "押すと、続きが後ろに乗ります")
            VStack(alignment: .leading, spacing: 10) {
                Text("これなら、何となく意味はわかると思います。")
                Text("順を追えば、分かります。")
            }
            .font(.title3.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .opacity(added ? 1 : 0)
            .animation(.easeInOut(duration: 0.8).delay(added ? 1 : 0), value: added)
            .accessibilityHidden(!added)
        } buttons: {
            // 英文を押さずに下のボタンを押した人にも、後ろに乗る様子を見せてから進む。
            StudyButton(added ? "次へ" : "続きを見る", highlighted: added) {
                if added { onNext() } else { add() }
            }
        }
    }

    private func add() {
        withAnimation(.easeOut(duration: 0.9)) { added = true }
    }
}

// MARK: - 3 理由

private struct ReasonPage: View {
    let onNext: () -> Void
    @State private var replay = 0

    var body: some View {
        OnboardingPage {
            Headline("英語を日本語の語順にしようとするから間に合わない")
            VStack(alignment: .leading, spacing: 12) {
                WordOrderFigure().id(replay)
                Button { replay += 1 } label: {
                    Label("もう一度見る", systemImage: "arrow.counterclockwise")
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            .boardCard()
            Text("積み上げてきた努力に、足りないものを足します")
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        } buttons: {
            StudyButton("やってみる", highlighted: true, action: onNext)
        }
    }
}

/// 英語を日本語の語順に並べ替えると、線が交差して行ったり来たりする様子。ゆっくり1回だけ動く。
private struct WordOrderFigure: View {
    private enum Piece: Hashable {
        case english(Int), japanese(Int)
    }

    private struct Frames: PreferenceKey {
        static let defaultValue: [Piece: Anchor<CGRect>] = [:]
        static func reduce(value: inout [Piece: Anchor<CGRect>], nextValue: () -> [Piece: Anchor<CGRect>]) {
            value.merge(nextValue()) { $1 }
        }
    }

    private static let english = ["I", "have", "a pen", "my father brought"]
    /// 日本語の順に、もとの英語が何番目か。
    private static let japanese: [(text: String, source: Int)] = [
        ("私は、", 0), ("父が持ってきた", 3), ("ペンを", 2), ("持っている", 1),
    ]
    private static let colors: [Color] = [.white, lemon, pink, sky]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(spacing: 84) {
            HStack(spacing: 0) {
                ForEach(Self.english.indices, id: \.self) { index in
                    if index > 0 { Spacer(minLength: 5) }
                    Text(Self.english[index])
                        .anchorPreference(key: Frames.self, value: .bounds) { [.english(index): $0] }
                }
            }
            .font(.system(size: 19, weight: .bold, design: .rounded))
            HStack(spacing: 0) {
                ForEach(Self.japanese.indices, id: \.self) { index in
                    if index > 0 { Spacer(minLength: 5) }
                    Text(Self.japanese[index].text)
                        .foregroundStyle(Self.colors[index])
                        .anchorPreference(key: Frames.self, value: .bounds) { [.japanese(index): $0] }
                        .opacity(shown ? 1 : 0)
                        .animation(step(index, after: 0.7), value: shown)
                }
            }
            .font(.system(size: 15, weight: .bold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .overlayPreferenceValue(Frames.self) { frames in
            GeometryReader { geometry in
                ForEach(Self.japanese.indices, id: \.self) { index in
                    if let from = frames[.english(Self.japanese[index].source)], let to = frames[.japanese(index)] {
                        line(from: geometry[from], to: geometry[to])
                            .trim(from: 0, to: shown || reduceMotion ? 1 : 0)
                            .stroke(Self.colors[index], style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .opacity(shown ? 1 : 0)
                            .animation(step(index), value: shown)
                    }
                }
            }
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("I have a pen my father brought を、「私は、父が持ってきたペンを持っている」と、日本語の語順に並べ替えている図")
    }

    private func step(_ index: Int, after delay: Double = 0) -> Animation {
        .easeInOut(duration: 0.9).delay(0.6 + Double(index) * 1.4 + delay)
    }

    private func line(from: CGRect, to: CGRect) -> Path {
        Path { path in
            let start = CGPoint(x: from.midX, y: from.maxY + 5)
            let end = CGPoint(x: to.midX, y: to.minY - 5)
            path.move(to: start)
            path.addCurve(to: end, control1: CGPoint(x: start.x, y: start.y + 36),
                          control2: CGPoint(x: end.x, y: end.y - 36))
        }
    }
}

// MARK: - 4 読んでみる

private struct ReadPage: View {
    let onNext: () -> Void
    @State private var understood = false

    /// 「ネコが運んでくる手紙」の最初の文。
    private static let sentence = Sentence(
        id: "onboarding-reading", text: "A gray cat came to my window one night.",
        translation: "ある夜、灰色のネコがうちの窓に来ました。",
        chunks: ["A gray cat came", "to my window", "one night."],
        level: 2, genres: [], verbs: [], prepositions: [], usages: nil, grammar: [],
        explanation: "to my window がネコの来た場所です。",
        acceptedAnswers: nil, sourceID: nil, standalone: false, vocabulary: nil
    )

    var body: some View {
        OnboardingPage {
            if understood {
                Headline("訳さなくても、\n分かりましたね。")
                VStack(alignment: .leading, spacing: 14) {
                    Text(Self.sentence.text).font(.title.weight(.semibold))
                    Text(Self.sentence.translation)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(CardSurface(cornerRadius: 16))
            } else {
                Headline("出てきた順に、\n読んでみてください。")
                ReadingExercise(sentence: Self.sentence, stage: .cumulative, after: nil, startingAtChunk: nil,
                                skipSharedPrefix: false, paused: false, onRespond: respond) { _ in EmptyView() }
            }
        } buttons: {
            if understood { StudyButton("次へ", highlighted: true, action: onNext) }
        }
    }

    private func respond(_ response: ReadingAttempt.Response) {
        switch response {
        case .understood: withAnimation(.easeInOut(duration: 0.35)) { understood = true }
        case .skipped: onNext()
        case .again, .explained: break
        }
    }
}

// MARK: - 5 書いてみる

private struct WritePage: View {
    let onNext: () -> Void
    @State private var showsExplanation = false

    private static let sentence = Sentence(
        id: "onboarding-writing", text: "We had lunch in the park.",
        translation: "私たちは公園で昼食を食べました。",
        chunks: ["We", "had lunch", "in the park."],
        level: 2, genres: [], verbs: [], prepositions: [], usages: nil, grammar: [],
        explanation: "We had lunch で文を作ってから、場所の in the park を後ろに足します。",
        acceptedAnswers: ["In the park we had lunch."], sourceID: nil, standalone: false, vocabulary: nil
    )

    var body: some View {
        OnboardingPage {
            VStack(alignment: .leading, spacing: 10) {
                Headline("今度は、書いてみてください。")
                Text("主語、動詞、句の順に、単語を押します。")
            }
            // isStarter にすると、この部品は学習記録に保存しない。
            WritingExercise(sentence: Self.sentence, nextTitle: "次へ", isStarter: true,
                            onExplain: { showsExplanation = true }) { _ in onNext() }
        } buttons: {
            EmptyView()
        }
        .sheet(isPresented: $showsExplanation) {
            NavigationStack {
                ScrollView { SentenceExplanation(sentence: Self.sentence).padding(20) }
                    .navigationTitle("解説")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { showsExplanation = false }
                        }
                    }
            }
            .foregroundStyle(ink)
        }
    }
}

// MARK: - 6 測れる

private struct LevelPage: View {
    let onToday: () -> Void
    let onHome: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    private let levels = Array(PracticeLevel.ids.prefix(6))

    var body: some View {
        OnboardingPage {
            Headline("読めた分だけ、\n上がっていきます。")
            Text("\(LevelProgress.label(levels[0]))レベルから始まります。何語の文まで読めるかが、数字で分かります。")
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(levels.indices, id: \.self) { index in
                    let height = 44 + CGFloat(index) * 34
                    VStack(spacing: 6) {
                        if index == 0 {
                            Text("ここから").font(.caption.weight(.bold)).fixedSize()
                        }
                        RoundedRectangle(cornerRadius: 8)
                            .fill(index == 0 ? board : sky)
                            .frame(height: shown || reduceMotion ? height : 0)
                        Text(LevelProgress.label(levels[index]))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(shown ? 1 : 0)
                    .animation(.easeOut(duration: 0.8).delay(0.3 + Double(index) * 0.4), value: shown)
                }
            }
            .frame(height: 270, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("4語、5語、6語と、読める文の長さが上がっていく図")
        } buttons: {
            StudyButton("今日の10分を始める", highlighted: true, action: onToday)
            StudyButton("ホームを見る", action: onHome)
        }
        .onAppear { shown = true }
    }
}
#endif
