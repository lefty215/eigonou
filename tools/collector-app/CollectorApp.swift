import Foundation
import SwiftUI

private let receiverFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/EigonouCollector", isDirectory: true)

private struct Snapshot: Decodable, Sendable {
    let documents: Int
    let ready: Int
    let held: Int
    let receivedAt: String

    enum CodingKeys: String, CodingKey {
        case documents, ready, held
        case receivedAt = "received_at_utc"
    }

    var receivedDate: Date? {
        ISO8601DateFormatter().date(from: receivedAt)
    }
}

private struct Receipt: Decodable, Sendable {
    let outcome: String
    let current: Snapshot?
    let error: String?
}

private enum Receiver {
    enum RunError: LocalizedError {
        case missingScript
        case invalidOutput(String)

        var errorDescription: String? {
            switch self {
            case .missingScript: "アプリ内の受信プログラムが見つかりません。"
            case .invalidOutput(let output): output
            }
        }
    }

    static func currentSnapshot() -> Snapshot? {
        let path = receiverFolder.appendingPathComponent("current.json")
        guard let data = try? Data(contentsOf: path) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func receive() throws -> Receipt {
        guard let script = Bundle.main.url(forResource: "receive_collector", withExtension: "py") else {
            throw RunError.missingScript
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-B", script.path, "receive"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if let receipt = try? JSONDecoder().decode(Receipt.self, from: data) { return receipt }
        let detail = String(decoding: data.prefix(4096), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        throw RunError.invalidOutput(detail.isEmpty ? "受信プログラムが終了しました（終了コード \(process.terminationStatus)）。" : detail)
    }
}

@main
struct CollectorApp: App {
    var body: some Scene {
        Window("英語脳 教材受信", id: "receiver") {
            ReceiverView()
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 460, height: 330)
    }
}

private struct ReceiverView: View {
    @State private var snapshot = Receiver.currentSnapshot()
    @State private var receiving = false
    @State private var message: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("英語脳 教材受信", systemImage: "tray.and.arrow.down")
                .font(.title2.bold())

            if let snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    Text("保存済み \(snapshot.documents) 件")
                        .font(.headline)
                    Text("受信可 \(snapshot.ready) 件・保留 \(snapshot.held) 件")
                    if let date = snapshot.receivedDate {
                        Text("最終受信 \(date.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                }
                .monospacedDigit()
            } else {
                Text("受信済みデータはありません")
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button("最新データを取得") { fetch() }
                    .buttonStyle(.borderedProminent)
                    .disabled(receiving)
                if receiving {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("受信・検証中")
                }
            }

            if let message {
                Text(message)
                    .foregroundStyle(error == nil ? Color.secondary : Color.red)
                    .textSelection(.enabled)
            }
            if let error {
                DisclosureGroup("エラーの詳細") {
                    Text(error)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(24)
        .frame(width: 460, alignment: .leading)
    }

    @MainActor
    private func fetch() {
        receiving = true
        message = "受信・検証中…"
        error = nil
        Task {
            defer { receiving = false }
            do {
                let receipt = try await Task.detached(priority: .userInitiated) {
                    try Receiver.receive()
                }.value
                snapshot = receipt.current ?? Receiver.currentSnapshot()
                switch receipt.outcome {
                case "received":
                    message = "検証が完了し、最新版を保存しました。"
                case "unchanged":
                    message = "すでに最新版です。"
                case "older_snapshot_ignored":
                    message = "Google Driveの更新待ちです。保存済みの最新版を使用できます。"
                default:
                    error = receipt.error ?? "受信に失敗しました。"
                    message = failureMessage(for: error)
                }
            } catch let failure {
                error = failure.localizedDescription
                message = failureMessage(for: error)
            }
        }
    }

    private func failureMessage(for detail: String?) -> String {
        if detail?.contains("PermissionError") == true {
            return "Google Driveを読み取れませんでした。アクセス確認が表示された場合は、許可してもう一度お試しください。"
        }
        return "最新版を取得できませんでした。Google Driveの同期状況を確認して、もう一度お試しください。"
    }
}
