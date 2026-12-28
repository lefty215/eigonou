import Foundation

/// 2回目の昇格のあと、ホームに戻ったときに、iOS標準のレビュー画面を1度だけ頼む。
@MainActor
final class ReviewRequest {
    static let shared = ReviewRequest()
    static let requiredPromotions = 2
    private static let askedKey = "reviewRequested"

    /// 昇格したあと、まだ頼んでいない。起動した直後に出さないよう、端末には残さない。
    private(set) var isPending = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// 昇格した直後に呼ぶ。total は、読む・書くを合わせたこれまでの昇格の回数。
    func notePromotion(total: Int) {
        guard total >= Self.requiredPromotions, !defaults.bool(forKey: Self.askedKey) else { return }
        isPending = true
    }

    /// 頼む番なら true。true を返すのは1度だけ。
    func take() -> Bool {
        guard isPending else { return false }
        isPending = false
        defaults.set(true, forKey: Self.askedKey)
        return true
    }
}
