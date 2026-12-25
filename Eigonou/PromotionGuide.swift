import FirebaseAppCheck
import FirebaseCore
import SwiftUI

/// 「次の昇格の目安」。協力した人の昇格の記録を送り、みんなの平均を受け取る。
/// 送るのは、読む・書くの別、レベル、昇格までに解いた文の数だけ。人や端末を見分ける番号は送らない。
@MainActor
@Observable
final class PromotionGuide {
    static let shared = PromotionGuide()

    /// 公開の手続きが済むまで false。true にすると、協力のお願い、設定の項目、ホームの目安が出て、送信も始まる。
    /// true にする前に docs/11_PROMOTION_GUIDE.md の準備を済ませること。
    private nonisolated static let isReleased = false

    /// 開発用のビルドでは、環境変数 EIGONOU_GUIDE_URL があれば試せる。
    nonisolated static var isAvailable: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["EIGONOU_GUIDE_URL"] != nil
        #else
        isReleased
        #endif
    }

    enum Answer: String { case joined, declined }

    /// まだ答えていなければ nil。
    private var answer: Answer?
    private var averages: [String: [String: Int]]
    @ObservationIgnored private var sent: Set<String>
    @ObservationIgnored private var fetchedAt: Date?
    @ObservationIgnored private var retryAt = Date.distantPast
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        answer = defaults.string(forKey: "promotionGuideAnswer").flatMap(Answer.init)
        averages = defaults.dictionary(forKey: "promotionGuideAverages") as? [String: [String: Int]] ?? [:]
        sent = Set(defaults.stringArray(forKey: "promotionGuideSent") ?? [])
        fetchedAt = defaults.object(forKey: "promotionGuideFetchedAt") as? Date
    }

    var isJoined: Bool { Self.isAvailable && answer == .joined }
    var shouldAsk: Bool { Self.isAvailable && answer == nil }

    func reply(_ answer: Answer) {
        self.answer = answer
        defaults.set(answer.rawValue, forKey: "promotionGuideAnswer")
        retryAt = .distantPast
        sync()
    }

    /// そのレベルから昇格した人が解いた文の数の平均。まだ集まっていなければ nil。
    func average(mode: TrainingMode, level: Int) -> Int? { averages[mode.rawValue]?[String(level)] }

    /// 送っていない昇格があるか、平均が1日より古いときだけ通信する。つながらなければ、あとでやり直す。
    func sync() {
        guard isJoined, !isSyncing, retryAt < .now, let connection = GuideConnection.current else { return }
        let records = LevelTracker.shared.levels.flatMap { mode, level in
            level.promotions.map { Record(mode: mode.rawValue, level: $0.level, sentences: $0.sentences) }
        }.filter { !sent.contains($0.key) }
        guard !records.isEmpty || (fetchedAt ?? .distantPast) < .now.addingTimeInterval(-86_400) else { return }
        isSyncing = true
        Task {
            do {
                averages = try await connection.send(records)
                fetchedAt = .now
                sent.formUnion(records.map(\.key))
                defaults.set(averages, forKey: "promotionGuideAverages")
                defaults.set(fetchedAt, forKey: "promotionGuideFetchedAt")
                defaults.set(sent.sorted(), forKey: "promotionGuideSent")
            } catch {
                retryAt = .now.addingTimeInterval(600)
            }
            isSyncing = false
            // 通信している間に昇格した分を送る。
            sync()
        }
    }

    struct Record: Encodable {
        let mode: String
        let level: Int
        let sentences: Int
        var key: String { "\(mode)_\(level)" }
    }
}

/// 受付プログラム（functions/index.js の promotionGuide）との通信。
/// Firebaseの部品に任せるとログイン中の利用者の番号なども付くので、必要なものだけを自分で送る。
private struct GuideConnection {
    let url: URL

    /// 開発用のビルドは、本物の平均に混ざらないようにつながない。
    /// 試すときは、環境変数 EIGONOU_GUIDE_URL に手元のエミュレーターのURLを入れる。
    @MainActor static var current: GuideConnection? {
        #if DEBUG
        ProcessInfo.processInfo.environment["EIGONOU_GUIDE_URL"].flatMap(URL.init).map(GuideConnection.init)
        #else
        FirebaseApp.app()?.options.projectID
            .flatMap { URL(string: "https://asia-northeast1-\($0).cloudfunctions.net/promotionGuide") }
            .map(GuideConnection.init)
        #endif
    }

    func send(_ records: [PromotionGuide.Record]) async throws -> [String: [String: Int]] {
        struct Body: Encodable {
            struct Content: Encodable { let records: [PromotionGuide.Record] }
            let data: Content
        }
        struct Reply: Decodable {
            struct Content: Decodable { let averages: [String: [String: Int]] }
            let result: Content
        }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // 既定の値には機種やOSの情報が入る。
        request.setValue("Eigonou", forHTTPHeaderField: "User-Agent")
        #if !DEBUG
        request.setValue(try await AppCheck.appCheck().token(forcingRefresh: false).token,
                         forHTTPHeaderField: "X-Firebase-AppCheck")
        #endif
        request.httpBody = try JSONEncoder().encode(Body(data: .init(records: records)))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Reply.self, from: data).result.averages
    }
}

/// 本物のアプリからの通信だと示す（App Attest）。使わない間は nil を返し、教材修正の通信に影響させない。
final class AppAttestFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        #if DEBUG
        nil
        #else
        PromotionGuide.isAvailable ? AppAttestProvider(app: app) : nil
        #endif
    }
}

/// 昇格した直後に、協力するかを聞く。
struct GuideConsentView: View {
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("次の昇格まで、あとどれくらい？").font(.title2.bold())
            Text("ご協力いただくと、「次の昇格の目安」が見られるようになります。")
            Text("送るのはレベルと解いた数だけ。名前は送りません。").font(.subheadline)
            Spacer()
            StudyButton("協力する", highlighted: true) { reply(.joined) }
            StudyButton("今はしない") { reply(.declined) }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
    }

    private func reply(_ answer: PromotionGuide.Answer) {
        PromotionGuide.shared.reply(answer)
        onDone()
    }
}

/// ホームのレベルの下に出す目安。
struct GuideNote: View {
    let levels: [TrainingMode: PracticeLevel]

    var body: some View {
        let guide = PromotionGuide.shared
        let modes = TrainingMode.allCases.filter { levels[$0]?.next != nil }
        let lines = modes.compactMap { mode -> String? in
            guard let level = levels[mode]?.current, let average = guide.average(mode: mode, level: level) else { return nil }
            return "\(mode.label)・\(LevelProgress.label(level))レベルの目安：みんなは平均\(average)文で昇格"
        }
        if guide.isJoined, !modes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lines, id: \.self) { Text($0) }
                if lines.isEmpty {
                    Text("目安は集計中です。集まりしだい表示します")
                } else if lines.count < modes.count {
                    Text("ほかの目安は集計中です。集まりしだい表示します")
                }
            }
            .font(.footnote)
            .foregroundStyle(ink.opacity(0.75))
        }
    }
}

/// 設定で、協力をいつでも始めたりやめたりできるようにする。
struct GuideSettingsSection: View {
    var body: some View {
        Section {
            Toggle("目安づくりに協力する", isOn: Binding(
                get: { PromotionGuide.shared.isJoined },
                set: { PromotionGuide.shared.reply($0 ? .joined : .declined) }))
        } header: {
            Text("次の昇格の目安")
        } footer: {
            Text("送るのはレベルと解いた数だけ。名前は送りません。やめると、新しい記録は送らず、目安も表示しません。")
        }
    }
}
