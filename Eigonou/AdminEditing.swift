import CryptoKit
import FirebaseAppCheck
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import SwiftUI

@MainActor
@Observable
final class AdminSession {
    private(set) var isSignedIn = false
    private(set) var isAdmin = false
    private(set) var isBusy = false
    private(set) var message: String?

    let isConfigured: Bool

    /// 教材を直す運営者用のログイン。配布用のビルドには出さず、前のログインも使わない。
    static let isOffered: Bool = {
        #if DEBUG
        true
        #else
        false
        #endif
    }()

    init() {
        if FirebaseApp.app() == nil,
           let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist",
                                       inDirectory: "FirebaseConfig"),
           let options = FirebaseOptions(contentsOfFile: path) {
            AppCheck.setAppCheckProviderFactory(AppAttestFactory())
            FirebaseApp.configure(options: options)
        }
        isConfigured = FirebaseApp.app() != nil
    }

    func restore() async {
        guard Self.isOffered, isConfigured, !isBusy, let user = Auth.auth().currentUser else { return }
        isSignedIn = true
        await authorize(uid: user.uid)
    }

    func signIn(email: String, password: String) async {
        guard isConfigured, !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            isSignedIn = true
            await authorize(uid: result.user.uid)
        } catch {
            message = "ログインできませんでした。メールアドレス、パスワード、通信状況を確認してください。"
        }
    }

    func signOut() {
        do {
            try Auth.auth().signOut()
            isSignedIn = false
            isAdmin = false
            message = nil
        } catch {
            message = "ログアウトできませんでした。"
        }
    }

    private func authorize(uid: String) async {
        do {
            // The rule authorizes this server read even when the document does not exist.
            _ = try await Firestore.firestore().collection("adminAccess").document(uid).getDocument(source: .server)
            isAdmin = Auth.auth().currentUser?.uid == uid
        } catch {
            if Auth.auth().currentUser?.uid == uid {
                isAdmin = false
            }
        }
    }

    func submit(id: String, lessonID: String, sentence: Sentence, chunks: [String], reason: String,
                isFlag: Bool) async throws {
        guard isAdmin, let uid = Auth.auth().currentUser?.uid else { throw SubmissionError.authorization }
        guard isFlag || (!chunks.isEmpty && chunks.joined() == sentence.text) else {
            throw SubmissionError.changedText
        }
        let snapshot = try JSONEncoder().encode([sentence.text] + sentence.chunks)
        let version = SHA256.hash(data: snapshot).map { String(format: "%02x", $0) }.joined()
        let fields: [String: Any] = [
            "editorUid": uid,
            "lessonId": lessonID,
            "sentenceId": sentence.id,
            "contentVersion": version,
            "sourceId": sentence.sourceID ?? "",
            "english": sentence.text,
            "beforeChunks": sentence.chunks,
            "afterChunks": isFlag ? [] : chunks,
            "kind": isFlag ? "flag" : "chunks",
            "reason": reason,
            "status": "pending",
            "createdAt": FieldValue.serverTimestamp(),
        ]
        try await Firestore.firestore().collection("materialCorrections").document(id).setData(fields)
    }

    private enum SubmissionError: Error {
        case authorization, changedText
    }
}

struct AdminLoginSection: View {
    @Environment(AdminSession.self) private var admin
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        Section("ログイン") {
            if admin.isSignedIn {
                LabeledContent("ログイン状態", value: "ログイン済み")
                Button("ログアウト", action: admin.signOut)
                    .disabled(admin.isBusy)
            } else if admin.isConfigured {
                TextField("メールアドレス", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("パスワード", text: $password)
                    .textContentType(.password)
                Button("ログイン") {
                    Task {
                        await admin.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                                           password: password)
                        password = ""
                    }
                }
                .disabled(email.isEmpty || password.isEmpty || admin.isBusy)
            } else {
                Text("このビルドではログインできません。")
            }
            if let message = admin.message {
                Text(message).font(.footnote)
            }
        }
    }
}

struct ChunkBoundaries {
    let text: String
    let words: [Range<String.Index>]
    let initial: Set<Int>

    init(text: String, chunks: [String]) {
        self.text = text
        let matches = /\S+/
        words = text.matches(of: matches).map(\.range)
        var offset = 0
        var boundaries = Set<Int>()
        for chunk in chunks.dropLast() {
            offset += chunk.matches(of: matches).count
            if offset > 0 && offset < words.count { boundaries.insert(offset) }
        }
        initial = boundaries
    }

    func slices(at boundaries: Set<Int>) -> [String] {
        var start = text.startIndex
        var chunks: [String] = []
        for index in boundaries.sorted() where words.indices.contains(index) && index > 0 {
            let boundary = words[index].lowerBound
            chunks.append(String(text[start..<boundary]))
            start = boundary
        }
        chunks.append(String(text[start...]))
        return chunks
    }
}

struct AdminCorrectionSheet: View {
    @Environment(AdminSession.self) private var admin
    @Environment(\.dismiss) private var dismiss
    let lesson: Lesson
    let sentence: Sentence
    private let splitter: ChunkBoundaries
    @State private var boundaries: Set<Int>
    @State private var reason = ""
    @State private var requestID = UUID().uuidString
    @State private var isSending = false
    @State private var didSend = false
    @State private var message: String?

    init(lesson: Lesson, sentence: Sentence) {
        self.lesson = lesson
        self.sentence = sentence
        let splitter = ChunkBoundaries(text: sentence.text, chunks: sentence.chunks)
        self.splitter = splitter
        _boundaries = State(initialValue: splitter.initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("修正前") {
                    Text(sentence.chunks.joined(separator: " / "))
                }
                Section("区切り位置") {
                    ForEach(splitter.words.indices.dropFirst(), id: \.self) { index in
                        let before = sentence.text[splitter.words[index - 1]]
                        let after = sentence.text[splitter.words[index]]
                        Button {
                            if boundaries.remove(index) == nil { boundaries.insert(index) }
                        } label: {
                            Label("\(before)  \(boundaries.contains(index) ? "/" : "·")  \(after)",
                                  systemImage: boundaries.contains(index) ? "scissors" : "link")
                        }
                        .accessibilityHint(boundaries.contains(index) ? "タップして結合" : "タップして分割")
                    }
                }
                Section("修正案") {
                    Text(splitter.slices(at: boundaries).map {
                        $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    }.joined(separator: " / "))
                    TextField("理由（任意）", text: $reason, axis: .vertical)
                }
                if let message { Text(message).font(.footnote) }
                if !didSend {
                    Section {
                        Button("区切りの修正を送る") { send(isFlag: false) }
                            .disabled(boundaries == splitter.initial)
                        Button("要修正の印だけ送る") { send(isFlag: true) }
                    }
                }
            }
            .disabled(isSending || !admin.isAdmin)
            .navigationTitle("教材の修正")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }.disabled(isSending)
                }
            }
            .interactiveDismissDisabled(isSending)
        }
    }

    private func send(isFlag: Bool) {
        guard !isSending, !didSend else { return }
        guard reason.count <= 500 else {
            message = "理由は500文字以内にしてください。"
            return
        }
        isSending = true
        message = nil
        Task {
            defer { isSending = false }
            do {
                try await admin.submit(id: requestID, lessonID: lesson.id, sentence: sentence,
                                       chunks: splitter.slices(at: boundaries), reason: reason, isFlag: isFlag)
                didSend = true
                message = "修正待ちとして送信しました。"
            } catch {
                message = "送信できませんでした。ログイン状態と通信状況を確認してください。"
            }
        }
    }
}
