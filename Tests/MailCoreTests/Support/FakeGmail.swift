import Foundation
import Synchronization
@testable import MailCore

/// In-memory Gmail: queries map to ordered thread ids; operations are recorded as strings.
final class FakeGmail: GmailAPI {
    struct State {
        var me = "sami.kiias@gmail.com"
        var lists: [String: [String]] = [:]
        var threads: [String: MailThread] = [:]
        var calls: [String] = []
        var failing: Set<String> = []          // operation names: "modify", "trash", "untrash", "list", "thread", "send"
        var offline = false
        var threadDelays: [String: Duration] = [:]
        var summaryDelay: Duration?
        var failingThreads: Set<String> = []
        var inboxUnread = 0
        var estimates: [String: Int] = [:]
        var sent: [(Data, String?)] = []
        var attachments: [String: Data] = [:]
        var sendAs: [SendAsSignature] = []
    }

    let state = Mutex(State())

    func update(_ body: (inout State) -> Void) { state.withLock { body(&$0) } }
    var calls: [String] { state.withLock { $0.calls } }
    var mutatingCalls: [String] { calls.filter { !$0.hasPrefix("list") && !$0.hasPrefix("summary") && !$0.hasPrefix("thread ") && !$0.hasPrefix("count") && $0 != "profile" } }

    @discardableResult
    func addThread(_ id: String, labels: Set<String> = [GmailLabel.inbox], subject: String? = nil, in queries: [String] = ["in:inbox"]) -> MailThread {
        let message = Message(
            id: "\(id)-m", threadID: id, from: MailAddress(name: "Lähettäjä \(id)", email: "\(id)@example.fi"),
            replyTo: [], to: [MailAddress(name: nil, email: "sami.kiias@gmail.com")], cc: [],
            date: Date(timeIntervalSince1970: 1_700_000_000), subject: subject ?? "Aihe \(id)", snippet: "…",
            textBody: "Viesti \(id)", htmlBody: nil, attachments: [], labelIDs: labels,
            messageIDHeader: "<\(id)@example.fi>", references: nil
        )
        let thread = MailThread(id: id, messages: [message])
        update { s in
            s.threads[id] = thread
            for q in queries { s.lists[q, default: []].append(id) }
        }
        return thread
    }

    private func record(_ call: String, op: String) throws {
        try state.withLock { s in
            s.calls.append(call)
            if s.offline { throw GmailError.offline }
            if s.failing.contains(op) { throw GmailError.http(500, "fail") }
        }
    }

    func profileEmail() async throws -> String {
        try record("profile", op: "profile")
        return state.withLock { $0.me }
    }

    func listThreads(query: String, pageToken: String?, maxResults: Int) async throws -> ThreadPage {
        try record("list \(query) \(pageToken ?? "-")", op: "list")
        let all = state.withLock { $0.lists[query] ?? [] }
        let offset = pageToken.flatMap(Int.init) ?? 0
        let slice = Array(all.dropFirst(offset).prefix(maxResults))
        let next = offset + slice.count < all.count ? String(offset + slice.count) : nil
        let threads = state.withLock { $0.threads }
        var versions: [String: String] = [:]
        for id in slice { if let t = threads[id] { versions[id] = Self.version(t) } }
        return ThreadPage(ids: slice, nextPageToken: next, estimate: all.count, versions: versions)
    }

    /// Stands in for Gmail's historyId: changes whenever anything a summary shows changes.
    static func version(_ t: MailThread) -> String {
        let labels = t.labelIDs.sorted().joined(separator: ",")
        return "\(t.messages.count)|\(t.messages.last?.id ?? "")|\(t.subject)|\(labels)"
    }

    func threadSummary(id: String, me: String?) async throws -> ThreadSummary {
        // Snapshot server state when the request arrives; a delayed response carries that older state.
        try record("summary \(id)", op: "summary")
        let snapshot = state.withLock { $0.threads[id] }
        if let delay = state.withLock({ $0.summaryDelay }) { try await Task.sleep(for: delay) }
        guard let t = snapshot else { throw GmailError.http(404, id) }
        let m = t.messages.last!
        return ThreadSummary(id: id, subject: t.subject, sender: m.from?.displayName ?? "", snippet: m.snippet,
                             date: m.date, labelIDs: t.labelIDs, hasAttachments: false, messageCount: t.messages.count)
    }

    func thread(id: String) async throws -> MailThread {
        let delay = state.withLock { $0.threadDelays[id] }
        if let delay { try await Task.sleep(for: delay) }
        try record("thread \(id)", op: "thread")
        guard let t = state.withLock({ $0.threads[id] }) else { throw GmailError.http(404, id) }
        return t
    }

    func modify(threadID: String, add: [String], remove: [String]) async throws {
        try record("modify \(threadID) +\(add.joined(separator: ",")) -\(remove.joined(separator: ","))", op: "modify")
        if state.withLock({ $0.failingThreads.contains(threadID) }) { throw GmailError.http(500, "fail") }
        update { s in
            guard var t = s.threads[threadID] else { return }
            for i in t.messages.indices {
                t.messages[i].labelIDs.formUnion(add)
                t.messages[i].labelIDs.subtract(remove)
            }
            s.threads[threadID] = t
        }
    }

    func trash(threadID: String) async throws {
        try record("trash \(threadID)", op: "trash")
        if state.withLock({ $0.failingThreads.contains(threadID) }) { throw GmailError.http(500, "fail") }
    }
    func untrash(threadID: String) async throws { try record("untrash \(threadID)", op: "untrash") }

    func send(raw: Data, threadID: String?) async throws {
        try record("send \(threadID ?? "-")", op: "send")
        update { $0.sent.append((raw, threadID)) }
    }

    func attachmentData(messageID: String, attachmentID: String) async throws -> Data {
        try record("attachment \(messageID)/\(attachmentID)", op: "attachment")
        return state.withLock { $0.attachments[attachmentID] } ?? Data()
    }

    func inboxUnreadCount() async throws -> Int {
        try record("count inbox", op: "count")
        return state.withLock { $0.inboxUnread }
    }

    func unreadEstimate(query: String) async throws -> Int {
        try record("count \(query)", op: "count")
        return state.withLock { $0.estimates[query] ?? 0 }
    }

    func sendAsSignatures() async throws -> [SendAsSignature] {
        try record("sendAs", op: "sendAs")
        return state.withLock { $0.sendAs }
    }
}
