import GoogleMobileAds
import SwiftUI

/// 広告の設定。開発用のビルドはGoogleのテスト用の広告だけを出す。
/// 配布用のビルドは App.xcconfig の本番のIDを使い、そろっていなければ広告もレッスンの制限も出さない。
@MainActor
enum Ads {
    enum Unit: String, CaseIterable {
        case rewarded = "AdUnitRewarded"
        case native = "AdUnitNative"
        case banner = "AdUnitBanner"

        var id: String {
            #if DEBUG
            // https://developers.google.com/admob/ios/test-ads
            switch self {
            case .rewarded: "ca-app-pub-3940256099942544/1712485313"
            case .native: "ca-app-pub-3940256099942544/3986624511"
            case .banner: "ca-app-pub-3940256099942544/2435281174"
            }
            #else
            Bundle.main.object(forInfoDictionaryKey: rawValue) as? String ?? ""
            #endif
        }
    }

    static let isAvailable: Bool = {
        #if DEBUG
        true
        #else
        let appID = Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String ?? ""
        return isProduction(appID, separator: "~") && Unit.allCases.allSatisfy { isProduction($0.id, separator: "/") }
        #endif
    }()

    /// 空欄と、Googleのテスト用のIDを除く。
    private static func isProduction(_ id: String, separator: Character) -> Bool {
        id.hasPrefix("ca-app-pub-") && id.contains(separator) && !id.contains("3940256099942544")
    }

    static func start() {
        guard isAvailable else { return }
        MobileAds.shared.requestConfiguration.maxAdContentRating = .general
        // 音が勝手に鳴らないようにする。本人が押したリワード広告の間だけ戻す。
        MobileAds.shared.isApplicationMuted = true
        MobileAds.shared.start()
    }
}

/// レッスンを開ける残りの数。
@MainActor
@Observable
final class LessonAccess {
    static let shared = LessonAccess()
    /// マスターアカウントでは、全部のレッスンを開く。無料の残りは減らさない。
    var opensAll = false

    private var allowance: LessonAllowance {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(allowance), forKey: LessonAllowance.storageKey) }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: LessonAllowance.storageKey),
           let saved = try? JSONDecoder().decode(LessonAllowance.self, from: data) {
            allowance = saved
        } else {
            allowance = LessonAllowance()
        }
    }

    func isLocked(_ id: String) -> Bool { !opensAll && Ads.isAvailable && !allowance.canOpen(id) }

    /// 開いたことを記録する。広告を見ないと開けないときは false。
    func open(_ id: String) -> Bool {
        if opensAll { return true }
        guard !isLocked(id) else { return false }
        if !allowance.isOpened(id) { allowance.open(id, free: !Ads.isAvailable) }
        if Ads.isAvailable, allowance.remaining <= 1 { RewardedAds.shared.prepare() }
        return true
    }

    /// 広告を見て5レッスン開けるようにする。広告を出せないときは、このレッスンをそのまま開く。
    /// 広告を途中で閉じたときは false。
    func unlock(_ id: String) async -> Bool {
        switch await RewardedAds.shared.show() {
        case .earned: allowance.addReward()
        case .unavailable: allowance.open(id, free: true)
        case .closed: return false
        }
        return true
    }

    /// 残りが少なくなってから、ブックに出す案内。
    var note: String? {
        guard Ads.isAvailable, !opensAll else { return nil }
        if allowance.freeRemaining > 20 { return nil }
        if allowance.freeRemaining > 0 { return "無料で開けるレッスン：あと\(allowance.remaining)" }
        if allowance.extra > 0 { return "広告で開けるレッスン：あと\(allowance.extra)" }
        return "広告を1回見ると、好きなレッスンを\(LessonAllowance.rewardSize)つ開けます。一度開いたレッスンは、ずっと読めます。"
    }
}

/// リワード広告の読み込みと表示。
@MainActor
@Observable
final class RewardedAds: NSObject, FullScreenContentDelegate {
    enum Outcome { case earned, closed, unavailable }

    static let shared = RewardedAds()
    /// 読み込みを待つ上限。過ぎたら広告なしでレッスンを開く。
    private static let patience = Duration.seconds(5)

    private(set) var isShowing = false
    @ObservationIgnored private var ad: RewardedAd?
    @ObservationIgnored private var loadedAt = Date.distantPast
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var earned = false
    @ObservationIgnored private var finish: CheckedContinuation<Outcome, Never>?

    func prepare() {
        // 読み込んだ広告は1時間で使えなくなる。
        if loadedAt < .now.addingTimeInterval(-3_300) { ad = nil }
        guard Ads.isAvailable, ad == nil, !isLoading else { return }
        isLoading = true
        Task {
            ad = try? await RewardedAd.load(with: Ads.Unit.rewarded.id, request: Request())
            loadedAt = .now
            isLoading = false
        }
    }

    func show() async -> Outcome {
        guard !isShowing else { return .closed }
        isShowing = true
        defer { isShowing = false }
        prepare()
        let deadline = ContinuousClock.now + Self.patience
        while ad == nil, isLoading, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let ad else { return .unavailable }
        self.ad = nil
        earned = false
        ad.fullScreenContentDelegate = self
        MobileAds.shared.isApplicationMuted = false
        defer { MobileAds.shared.isApplicationMuted = true }
        return await withCheckedContinuation { continuation in
            finish = continuation
            ad.present(from: nil) { [weak self] in self?.earned = true }
        }
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        end(earned ? .earned : .closed)
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        end(.unavailable)
    }

    private func end(_ outcome: Outcome) {
        finish?.resume(returning: outcome)
        finish = nil
    }
}

/// 無料の分を開き終わったあと、まだ開いていないレッスンの代わりに出す。
struct LockedLessonView: View {
    let lessonID: String
    let onUnlock: () -> Void
    @State private var closedEarly = false

    var body: some View {
        let isShowing = RewardedAds.shared.isShowing
        VStack(alignment: .leading, spacing: 14) {
            Text("無料の\(LessonAllowance.freeLimit)レッスンを開き終わりました")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("広告を1回見ると、好きなレッスンを\(LessonAllowance.rewardSize)つ開けます。一度開いたレッスンは、ずっと読めます。")
            StudyButton(isShowing ? "広告を準備しています" : "広告を見て\(LessonAllowance.rewardSize)レッスン開く",
                        highlighted: true, systemImage: "play.rectangle") {
                closedEarly = false
                Task {
                    if await LessonAccess.shared.unlock(lessonID) { onUnlock() } else { closedEarly = true }
                }
            }
            .disabled(isShowing)
            if closedEarly {
                Text("広告を最後まで見ると開きます。").font(.subheadline)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardSurface(cornerRadius: 16))
        .onAppear { RewardedAds.shared.prepare() }
    }
}

// MARK: - 表示型の広告

private struct AdLabel: View {
    var body: some View {
        Text("広告")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(ink.opacity(0.75))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(ink.opacity(0.4)) }
    }
}

/// 結果画面の下に置く小さな広告。押し間違えないように、上のボタンから離す。昇格の知らせとは重ねない。
struct ResultAd: View {
    @State private var width: CGFloat = 0
    @State private var height: CGFloat = 50
    @State private var failed = false

    var body: some View {
        if Ads.isAvailable, LevelTracker.shared.change == nil {
            VStack(alignment: .leading, spacing: 6) {
                AdLabel()
                if failed {
                    HouseAdRow()
                } else if width > 0 {
                    AdBanner(width: width, height: $height, failed: $failed)
                        .frame(width: width, height: height)
                        .id(width)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded(.down) } action: { width = $0 }
            .padding(.top, 32)
        }
    }
}

private struct AdBanner: UIViewRepresentable {
    let width: CGFloat
    @Binding var height: CGFloat
    @Binding var failed: Bool

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: inlineAdaptiveBanner(width: width, maxHeight: 60))
        banner.adUnitID = Ads.Unit.banner.id
        banner.delegate = context.coordinator
        banner.load(Request())
        return banner
    }

    func updateUIView(_ banner: BannerView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(height: $height, failed: $failed) }

    @MainActor
    final class Coordinator: NSObject, BannerViewDelegate {
        private let height: Binding<CGFloat>
        private let failed: Binding<Bool>
        private var hasAd = false

        init(height: Binding<CGFloat>, failed: Binding<Bool>) {
            self.height = height
            self.failed = failed
        }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            hasAd = true
            height.wrappedValue = max(bannerView.adSize.size.height, 32)
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            if !hasAd { failed.wrappedValue = true }
        }
    }
}

/// ブックの一覧に混ぜる広告1枠の中身。画面を作り直しても、1時間は同じ広告を使う。
@MainActor
@Observable
final class BookAdSlot: NSObject, NativeAdLoaderDelegate {
    /// 何冊ごとに1枠はさむか（仮）。
    nonisolated static let interval = 10
    private static var slots: [Int: BookAdSlot] = [:]

    static func slot(_ index: Int) -> BookAdSlot {
        if let slot = slots[index] { return slot }
        let slot = BookAdSlot()
        slots[index] = slot
        return slot
    }

    private(set) var ad: NativeAd?
    private(set) var failed = false
    @ObservationIgnored private var updatedAt = Date.distantPast
    @ObservationIgnored private var loader: AdLoader?

    func load() {
        let age = Date.now.timeIntervalSince(updatedAt)
        guard loader == nil, ad == nil ? age > 60 : age > 3_300 else { return }
        let loader = AdLoader(adUnitID: Ads.Unit.native.id, rootViewController: nil, adTypes: [.native], options: nil)
        loader.delegate = self
        self.loader = loader
        loader.load(Request())
    }

    func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
        ad = nativeAd
        finish(failed: false)
    }

    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
        ad = nil
        finish(failed: true)
    }

    private func finish(failed: Bool) {
        self.failed = failed
        updatedAt = .now
        loader = nil
    }
}

/// 本のカードと同じ大きさの広告。
struct BookAdCard: View {
    let index: Int

    var body: some View {
        let slot = BookAdSlot.slot(index)
        Group {
            if let ad = slot.ad {
                NativeAdCard(ad: ad)
            } else if slot.failed {
                HouseAdCard()
            } else {
                AdLabel()
                    .padding(11)
                    .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
            }
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(muted).allowsHitTesting(false) }
        .onAppear { slot.load() }
    }
}

private struct NativeAdCard: UIViewRepresentable {
    let ad: NativeAd

    func makeUIView(context: Context) -> NativeAdCardView { NativeAdCardView() }

    func updateUIView(_ view: NativeAdCardView, context: Context) {
        if view.nativeAd !== ad { view.show(ad) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NativeAdCardView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let size = uiView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                  withHorizontalFittingPriority: .required,
                                                  verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: size.height)
    }
}

private final class NativeAdCardView: NativeAdView {
    private let media = MediaView()
    private let headline = NativeAdCardView.label(.headline, lines: 3)
    private let detail = NativeAdCardView.label(.subheadline, lines: 4)
    private let button = NativeAdCardView.label(.subheadline, lines: 1)

    init() {
        super.init(frame: .zero)
        backgroundColor = .white
        media.contentMode = .scaleAspectFill
        media.clipsToBounds = true

        let badge = Self.label(.caption2, lines: 1)
        badge.text = " 広告 "
        badge.layer.borderWidth = 1
        badge.layer.borderColor = UIColor(ink).withAlphaComponent(0.4).cgColor
        badge.layer.cornerRadius = 4
        badge.setContentHuggingPriority(.required, for: .horizontal)

        button.textAlignment = .center
        button.backgroundColor = UIColor(sky)
        button.layer.cornerRadius = 8
        button.clipsToBounds = true
        // 押したことはSDKが受け取る。
        button.isUserInteractionEnabled = false

        let texts = UIStackView(arrangedSubviews: [badge, headline, detail, button])
        texts.axis = .vertical
        texts.alignment = .leading
        texts.spacing = 6
        for view in [media, texts] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let bottom = texts.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            media.topAnchor.constraint(equalTo: topAnchor),
            media.leadingAnchor.constraint(equalTo: leadingAnchor),
            media.trailingAnchor.constraint(equalTo: trailingAnchor),
            media.heightAnchor.constraint(equalToConstant: 125),
            texts.topAnchor.constraint(equalTo: media.bottomAnchor, constant: 11),
            texts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            texts.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            bottom,
            button.widthAnchor.constraint(equalTo: texts.widthAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
        ])
        mediaView = media
        headlineView = headline
        bodyView = detail
        callToActionView = button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ ad: NativeAd) {
        headline.text = ad.headline
        detail.text = ad.body
        detail.isHidden = ad.body == nil
        button.text = ad.callToAction
        button.isHidden = ad.callToAction == nil
        media.mediaContent = ad.mediaContent
        // 中身を入れ終えてから渡す。
        nativeAd = ad
    }

    private static func label(_ style: UIFont.TextStyle, lines: Int) -> UILabel {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = UIColor(ink)
        label.numberOfLines = lines
        return label
    }
}

// MARK: - Itelettaの自社広告（広告を出せないときに出す）

private enum HouseAd {
    static let url = URL(string: "https://iteletta.jp/")!
    static let text = "繰り返す作業の準備、実施、記録、共有を、早く、楽しく、楽に。"
}

private struct HouseAdCard: View {
    var body: some View {
        Link(destination: HouseAd.url) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Iteletta")
                    .font(.title2.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 125)
                    .background(muted)
                VStack(alignment: .leading, spacing: 6) {
                    AdLabel()
                    Text(HouseAd.text)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("くわしく見る").font(.caption.weight(.semibold))
                }
                .multilineTextAlignment(.leading)
                .padding(11)
            }
            .foregroundStyle(ink)
        }
    }
}

private struct HouseAdRow: View {
    var body: some View {
        Link(destination: HouseAd.url) {
            HStack(spacing: 10) {
                Text("Iteletta").font(.subheadline.weight(.heavy))
                Text(HouseAd.text).font(.caption)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(ink)
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(CardSurface(cornerRadius: 10))
        }
    }
}
