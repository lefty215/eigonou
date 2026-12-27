import Foundation
import Observation

/// 公式からのお知らせ1件。文は公式サイトの notices.json（site/notices.json）に置く。
struct Notice: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    /// 「2027-01-01」の形。
    let date: String
    let body: String
    var url: String?

    var dateLabel: String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[0])年\(parts[1])月\(parts[2])日" : date
    }

    /// 空のとき、https でないときは、リンクを出さない。
    var link: URL? {
        guard let url, let link = URL(string: url), link.scheme == "https", link.host() != nil else { return nil }
        return link
    }

    static func list(from data: Data) throws -> [Notice] {
        struct File: Decodable { let notices: [Notice] }
        return try JSONDecoder().decode(File.self, from: data).notices
    }
}

/// お知らせを読みに行き、最後に読めた分と、見たものを端末に残す。
/// ファイルがまだないときや、つながらないときは、前に読めた分のまま何も出さない。
@MainActor @Observable
final class NoticeCenter {
    static let shared = NoticeCenter()
    private static let source = URL(string: "https://eigonou.iteletta.jp/notices.json")!

    private(set) var notices: [Notice]
    private var seen: Set<String>
    @ObservationIgnored private var nextCheck = Date.distantPast
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        notices = defaults.data(forKey: "notices").flatMap { try? JSONDecoder().decode([Notice].self, from: $0) } ?? []
        seen = Set(defaults.stringArray(forKey: "seenNoticeIDs") ?? [])
    }

    var hasUnread: Bool { notices.contains { !seen.contains($0.id) } }

    func markAllSeen() {
        guard hasUnread else { return }
        seen.formUnion(notices.map(\.id))
        defaults.set(seen.sorted(), forKey: "seenNoticeIDs")
    }

    /// ホームに戻るたびに呼ばれるので、10分に1回までにする。
    func refresh() async {
        guard nextCheck < .now else { return }
        nextCheck = .now.addingTimeInterval(600)
        var request = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        // 既定の値には機種やOSの情報が入る。
        request.setValue("Eigonou", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = try? Notice.list(from: data) else { return }
        notices = latest
        defaults.set(try? JSONEncoder().encode(latest), forKey: "notices")
    }
}
