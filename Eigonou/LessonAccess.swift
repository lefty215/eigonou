import Foundation

/// ブックのレッスンを、無料の分と広告で開いた分だけ開けるようにする記録。
/// スターターとトレーニングは数えない。一度開いたレッスンは、ずっと開ける。
struct LessonAllowance: Codable, Equatable {
    static let storageKey = "lessonAllowance"
    static let freeLimit = 200
    static let rewardSize = 5

    private(set) var opened: Set<String> = []
    /// 広告で増えた分の残り。
    private(set) var extra = 0

    var freeRemaining: Int { max(0, Self.freeLimit - opened.count) }
    var remaining: Int { freeRemaining + extra }

    func isOpened(_ id: String) -> Bool { opened.contains(id) }
    func canOpen(_ id: String) -> Bool { isOpened(id) || remaining > 0 }

    /// 開けたら true。無料の分から先に使う。`free` は、広告を出せないときに残りを使わず開く。
    @discardableResult
    mutating func open(_ id: String, free: Bool = false) -> Bool {
        if isOpened(id) { return true }
        guard free || remaining > 0 else { return false }
        if !free, freeRemaining == 0 { extra -= 1 }
        opened.insert(id)
        return true
    }

    mutating func addReward() { extra += Self.rewardSize }
}
