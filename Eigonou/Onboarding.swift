import SwiftUI

/// 初めて開いたときの案内。画面の見方、使う順序、読む・書くのやり方、レベルの上がり方を5枚で見せる。
/// 中の画面は、縮めて描いた見本。押しても動かず、学習記録にもレベルにも数えない。
/// ホームや練習の画面の見た目を変えたら、ここの見本も合わせる。
struct OnboardingView: View {
    enum Finish {
        case today, home
    }

    private enum Page: Int, CaseIterable {
        case home, daily, read, write, level
    }

    private static let finishedKey = "onboardingFinished"

    /// 案内を終えた人と、案内ができる前から使っている人には、自動では出さない。
    static var isNeeded: Bool {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: finishedKey), defaults.string(forKey: "lessonID") == nil else { return false }
        let history = TrainingHistoryRepository()
        return ((try? history.loadStarter().attempts) ?? []).isEmpty
            && ((try? history.loadSubject().attempts) ?? []).isEmpty
            && ((try? history.loadWriting().attempts) ?? []).isEmpty
            && ((try? history.loadReading().attempts) ?? []).isEmpty
    }

    let onFinish: (Finish) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = Page.home

    var body: some View {
        VStack(spacing: 0) {
            OnboardingHeader(index: page.rawValue, count: Page.allCases.count,
                             onBack: { move(to: page.rawValue - 1) }, onSkip: { finish(.home) })
            OnboardingPage {
                switch page {
                case .home: HomeGuide()
                case .daily: DailyGuide()
                case .read: ReadGuide()
                case .write: WriteGuide()
                case .level: LevelGuide()
                }
            } buttons: {
                if page == .level {
                    StudyButton("今日の10分を始める", highlighted: true) { finish(.today) }
                } else {
                    StudyButton("次へ", highlighted: true) { move(to: page.rawValue + 1) }
                }
            }
            // 次の1枚は、いつも上から見せる。
            .id(page)
            .transition(.opacity)
        }
        .foregroundStyle(ink)
        .tint(ink)
        .background(paper.ignoresSafeArea())
    }

    private func move(to index: Int) {
        guard let target = Page(rawValue: index) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { page = target }
    }

    private func finish(_ finish: Finish) {
        UserDefaults.standard.set(true, forKey: Self.finishedKey)
        onFinish(finish)
    }
}

/// 戻る、何枚目か、飛ばす。
struct OnboardingHeader: View {
    let index: Int
    let count: Int
    /// 最後の1枚にホームへ行くボタンがあるときは、「飛ばす」を隠す。
    var hidesSkip = false
    let onBack: () -> Void
    let onSkip: () -> Void

    private var isFirst: Bool { index == 0 }

    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 60, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("前の画面に戻る")
            .opacity(isFirst ? 0 : 1)
            .disabled(isFirst)
            .accessibilityHidden(isFirst)
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { item in
                    Capsule()
                        .fill(item == index ? board : muted)
                        .frame(width: item == index ? 18 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count)枚中\(index + 1)枚目")
            Spacer()
            Button(action: onSkip) {
                Text("飛ばす")
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 60, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .opacity(hidesSkip ? 0 : 1)
            .disabled(hidesSkip)
            .accessibilityHidden(hidesSkip)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
    }
}

/// 上に見出しと中身、下にボタン。文字を大きくしている人は、中身をスクロールできる。
struct OnboardingPage<Content: View, Buttons: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) { buttons }
                .frame(maxWidth: 560)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(paper)
        }
    }
}

/// 決めた位置で改行する見出し。幅が足りないときは、文字を少し小さくして行の形を保つ。
private struct GuideHeadline: View {
    let text: String
    @ScaledMetric(relativeTo: .title) private var scale = 1.0

    init(_ text: String) { self.text = text }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(28).fixedSize()
            line(26).fixedSize()
            line(24).fixedSize()
            line(22).fixedSize()
            line(22).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func line(_ size: CGFloat) -> some View {
        Text(text).font(.system(size: size * scale, weight: .heavy)).lineSpacing(5)
    }
}

private struct ModeTag: View {
    let mode: TrainingMode

    var body: some View {
        Text(mode.label)
            .font(.title3.weight(.heavy))
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
            .background(mode.color, in: RoundedRectangle(cornerRadius: 8))
    }
}

private extension View {
    /// 画面の見本。押しても動かない。形が崩れないように、文字の大きさに上限を付ける。
    /// 読み上げでは、中身の代わりに説明を1つ読む。
    func sample(_ label: String) -> some View {
        dynamicTypeSize(...DynamicTypeSize.xLarge)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }

    func note() -> some View {
        font(.subheadline)
            .lineSpacing(6)
            .foregroundStyle(ink.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - 1 ホームの見方

private struct HomeGuide: View {
    private static let places = [
        (title: "今日の10分", detail: "毎日、ここから"),
        (title: "今のレベル", detail: "読む・書く、それぞれ"),
        (title: "続きから", detail: "前に開いたレッスン"),
        (title: "今日の学習", detail: "押すと、学習記録"),
        (title: "下のタブ", detail: "練習を、自分で選ぶ"),
    ]
    private static let width = 214.0

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GuideHeadline("ホームで見るのは、\nこの5つです。")
        if typeSize.isAccessibilitySize {
            pictureWithList
        } else {
            // 説明は見本の右に付ける。幅が足りない画面では、見本の下に並べる。
            ViewThatFits(in: .horizontal) {
                picture(showsCallouts: true)
                    .frame(minWidth: 318, idealWidth: 318, maxWidth: .infinity, alignment: .leading)
                pictureWithList
            }
        }
    }

    private var pictureWithList: some View {
        VStack(alignment: .leading, spacing: 20) {
            picture(showsCallouts: false)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Self.places.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)").font(.subheadline.bold())
                        callout(index)
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func picture(showsCallouts: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Text("英語脳").font(.system(size: 17, weight: .heavy))
                Spacer()
                ForEach(["bell", "gearshape"], id: \.self) { icon in
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 23, height: 23)
                        .background(muted, in: Circle())
                }
            }
            .padding(.horizontal, 10)
            .frame(width: Self.width)
            place(0, showsCallouts) {
                entry("今日の10分", "スターター → 読み物", icon: "play.fill", color: .white.opacity(0.18))
                    .foregroundStyle(.white)
                    .background(board, in: RoundedRectangle(cornerRadius: 9))
            }
            place(1, showsCallouts) {
                HStack(spacing: 7) {
                    level("読む", "読めた")
                    level("書く", "正解した")
                }
            }
            place(2, showsCallouts) {
                entry("続きから", "ビジネス修士号｜修了に必要なこと", icon: "play.fill", color: sky)
                    .background(CardSurface(cornerRadius: 9))
            }
            place(3, showsCallouts) { today }
            VStack(spacing: 7) {
                entry("スターター", "読む：ステージ1　誰が何をする\n書く：ステージ1　誰が何をする", icon: "flag", color: lemon)
                    .background(CardSurface(cornerRadius: 9))
                entry("トレーニング", "主語、動詞、句の練習", icon: "dumbbell", color: mint)
                    .background(CardSurface(cornerRadius: 9))
            }
            .padding(.horizontal, 10)
            .frame(width: Self.width)
            place(4, showsCallouts) { tabs }
        }
        .padding(.vertical, 12)
        .background(alignment: .leading) { CardSurface(cornerRadius: 18).frame(width: Self.width) }
        .sample("ホームの見本。" + Self.places.map { "\($0.title)、\($0.detail)" }.joined(separator: "。"))
    }

    /// 見本の1か所と、その右に付ける番号と説明。
    private func place<Content: View>(_ index: Int, _ showsCallout: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 0) {
            content()
                .padding(.horizontal, 10)
                .frame(width: Self.width)
            Text("\(index + 1)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(board, in: Circle())
                .background { Circle().fill(.white).padding(-2) }
                .padding(.leading, -11)
            if showsCallout {
                callout(index)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.leading, 7)
            }
            Spacer(minLength: 0)
        }
    }

    private func callout(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Self.places[index].title).font(.subheadline.bold())
            Text(Self.places[index].detail).font(.caption).foregroundStyle(ink.opacity(0.8))
        }
    }

    private func entry(_ title: String, _ detail: String, icon: String, color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 10, weight: .bold))
                Text(detail).font(.system(size: 8)).lineSpacing(2)
            }
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            chevron
        }
        .padding(8)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 7, weight: .semibold))
    }

    private func level(_ title: String, _ verb: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 8))
            Text("4語レベル").font(.system(size: 12, weight: .bold))
            Capsule().fill(muted).frame(height: 2)
            Text("\(verb)英文はまだ0文\n45文で5語レベルへ").font(.system(size: 7)).lineSpacing(2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardSurface(cornerRadius: 9))
    }

    private var today: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("今日の学習").font(.system(size: 9, weight: .bold))
                Spacer()
                Text("学習記録").font(.system(size: 8))
                chevron
            }
            HStack(spacing: 0) {
                ForEach([("文", "読む"), ("問", "書く"), ("問", "主語"), ("問", "スターター")], id: \.1) { unit, label in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text("0").font(.system(size: 12, weight: .bold))
                            Text(unit).font(.system(size: 7))
                        }
                        Text(label).font(.system(size: 7)).fixedSize()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(8)
        .background(CardSurface(cornerRadius: 9))
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach([("ホーム", "house.fill"), ("スターター", "flag.fill"), ("トレーニング", "dumbbell.fill"), ("ブック", "book.fill")],
                    id: \.0) { title, icon in
                VStack(spacing: 2) {
                    Image(systemName: icon).font(.system(size: 11)).frame(height: 14)
                    Text(title).font(.system(size: 6.5, weight: .semibold)).fixedSize()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(title == "ホーム" ? muted : .clear, in: Capsule())
            }
        }
        .padding(3)
        .background { Capsule().fill(.white).overlay { Capsule().strokeBorder(muted) } }
    }
}

// MARK: - 2 使う順序

private struct DailyGuide: View {
    var body: some View {
        GuideHeadline("毎日の練習は、\nここを押すだけです。")
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "play.fill")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.18), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("今日の10分").font(.title3.bold())
                    Text("スターター → 読み物").font(.subheadline)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            }
            .padding(14)
            .foregroundStyle(.white)
            .background(board, in: RoundedRectangle(cornerRadius: 16))
            HStack(alignment: .top, spacing: 4) {
                step("復習", "間違えた問題が\nあるときだけ")
                Text("→").bold()
                step("スターター", "10問")
                Text("→").bold()
                step("読み物", "1本")
            }
        }
        .sample("ホームの「今日の10分」を押すと、復習、スターター10問、読み物1本の順に進みます。復習は、間違えた問題があるときだけです。")
        VStack(alignment: .leading, spacing: 0) {
            Text("もっと練習したい日は")
                .font(.headline)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            row("最初に進めるなら", "スターター", "短い文から、順番に", icon: "flag", color: lemon)
            row("文の組み立てが苦手なら", "トレーニング", "主語、動詞、句に分けて", icon: "dumbbell", color: mint)
            row("慣れてきたら", "ブック", "長い文章を、好きな話で", icon: "book", color: sky)
        }
    }

    private func step(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.callout.bold()).lineLimit(1)
            Text(detail)
                .font(.caption)
                .foregroundStyle(ink.opacity(0.8))
                .multilineTextAlignment(.center)
        }
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
    }

    private func row(_ when: String, _ title: String, _ detail: String, icon: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.headline)
                .frame(width: 40, height: 40)
                .background(color, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(when).font(.caption).foregroundStyle(ink.opacity(0.8))
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline)
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { muted.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 3 読む

private struct ReadGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModeTag(mode: .reading)
            GuideHeadline("英文が、\n前から少しずつ出てきます。")
            Text("出てきた順に、意味をつかみます。")
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 4) {
            chunk("The boy")
            Text("→").bold()
            chunk("helps")
            Text("→").bold()
            chunk("his sister.")
        }
        .sample("The boy、helps、his sister. の順に、1つずつ出てくる見本")
        VStack(alignment: .leading, spacing: 12) {
            Text("最後まで出たら、どちらかを押します")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                Toggle("単語はわかる", isOn: .constant(false))
                StudyButton("意味はだいたいわかった", highlighted: true) {}
                StudyButton("意味に自信がない") {}
            }
            .padding(12)
            .background(CardSurface(cornerRadius: 16))
            .sample("ボタンの見本。「意味はだいたいわかった」と「意味に自信がない」")
            Text("自信がなくても、進んで大丈夫です。\nどちらを押しても、次に意味を確かめる問題が出ます。").note()
        }
    }

    private func chunk(_ text: String) -> some View {
        Text(text)
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(CardSurface(cornerRadius: 12))
    }
}

// MARK: - 4 書く

private struct WriteGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModeTag(mode: .writing)
            GuideHeadline("単語を押して、\n前から順に英文を作ります。")
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("ある夜、灰色のネコがうちの窓に来ました。")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                .background(CardSurface(cornerRadius: 14))
            words(["A", "gray", "cat"], color: sky)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CardSurface(cornerRadius: 12))
            words(["my", "night", "came", "to", "one", "window"], color: muted)
            HStack {
                StudyButton("やり直す") {}
                StudyButton("答え合わせ", highlighted: true) {}
            }
        }
        .padding(12)
        .background(CardSurface(cornerRadius: 16))
        .sample("「ある夜、灰色のネコがうちの窓に来ました。」を見て、A、gray、cat と、前から順に単語を並べている見本")
        Text("押し間違えたら、並べた単語を押すと戻せます。\n「答え合わせ」は、途中でも押せます。").note()
    }

    private func words(_ words: [String], color: Color) -> some View {
        WordRow {
            ForEach(words, id: \.self) { word in
                Text(word)
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minWidth: 40, minHeight: 40)
                    .background(color, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

// MARK: - 5 レベル

private struct LevelGuide: View {
    private let first = LevelProgress.label(PracticeLevel.ids[0])
    private let second = LevelProgress.label(PracticeLevel.ids[1])

    var body: some View {
        GuideHeadline("読めた分だけ、\nレベルが上がります。")
        HStack(spacing: 12) {
            card("読む", "読めた")
            card("書く", "正解した")
        }
        .fixedSize(horizontal: false, vertical: true)
        .sample("ホームのレベルの見本。読む、\(first)レベル。書く、\(first)レベル")
        Text("「\(first)レベル」の数字は、\(Text("1文の単語の数").bold())です。\n上がるほど、長い文が読めています。").note()
        VStack(spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(15), spacing: 9), count: 10), spacing: 7) {
                ForEach(0..<PracticeLevel.windowSize, id: \.self) { index in
                    Circle().fill(index < PracticeLevel.promotionCount ? mintBar : muted).frame(height: 15)
                }
            }
            Text("最近の\(PracticeLevel.windowSize)文のうち、\(Text("\(PracticeLevel.promotionCount)文").font(.headline))読めたら")
                .font(.subheadline)
            Text("\(first)レベル　→　\(second)レベル").font(.title3.bold())
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(CardSurface(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        Text("「書く」は、正解した文を数えます。\nレベルを押すと、学習記録が見られます。").note()
    }

    private func card(_ title: String, _ verb: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline)
            Text("\(first)レベル").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
            Capsule().fill(muted).frame(height: 4)
            Text("\(verb)英文はまだ0文\n\(PracticeLevel.promotionCount)文で\(second)レベルへ")
                .font(.caption)
                .lineSpacing(3)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .foregroundStyle(ink.opacity(0.75))
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardSurface(cornerRadius: 16))
    }
}
