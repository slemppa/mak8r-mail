import Foundation
import Observation

public enum NewMailEvent: Equatable, Sendable {
    case single(ThreadSummary)
    case summary(count: Int)

    public var threadID: String? {
        if case .single(let summary) = self { return summary.id }
        return nil
    }
}

/// Decides which unread inbox threads are new since the previous check.
/// The first check only records a baseline so launching the app does not flood notifications.
public struct NewMailDetector: Sendable {
    /// Message counts of the threads seen last time; a thread that grew got a new reply.
    private var seen: [String: Int]?
    private var acknowledged: Set<String> = []
    /// When the last list was cut off, the oldest date on it: anything older only slid up
    /// from below the cut because a thread above it was read.
    private var floor: Date?
    public let maxIndividual: Int

    public init(maxIndividual: Int = 3) {
        self.maxIndividual = maxIndividual
    }

    /// `truncated`: more unread threads exist than `unread` holds.
    public mutating func process(_ unread: [ThreadSummary], truncated: Bool = false) -> [NewMailEvent] {
        defer {
            // A thread read in between and unread again counts as new.
            seen = Dictionary(unread.map { ($0.id, $0.messageCount) }, uniquingKeysWith: max)
            floor = truncated ? unread.map(\.date).min() : nil
            acknowledged = []
        }
        guard let seen else { return [] }
        let fresh = unread.filter { s in
            if acknowledged.contains(s.id) { return false }
            if let count = seen[s.id] { return s.messageCount > count }
            return floor.map { s.date > $0 } ?? true
        }
        if fresh.count > maxIndividual { return [.summary(count: fresh.count)] }
        return fresh.map { .single($0) }
    }

    /// Treats `id` as already seen, e.g. when the user marked it unread themselves.
    public mutating func acknowledge(_ id: String) {
        acknowledged.insert(id)
    }
}

/// Polls unread inbox threads independently of the view on screen; feeds the menu bar,
/// the Dock badge and new-mail notifications.
@MainActor @Observable
public final class InboxMonitor {
    public private(set) var unread: [ThreadSummary] = []
    public private(set) var unreadCount = 0

    @ObservationIgnored private let api: GmailAPI
    @ObservationIgnored private var detector = NewMailDetector()
    @ObservationIgnored private let limit: Int
    @ObservationIgnored private let summaries: SummaryCache

    public init(api: GmailAPI, limit: Int = 20, summaries: SummaryCache = SummaryCache()) {
        self.api = api
        self.limit = limit
        self.summaries = summaries
    }

    @ObservationIgnored private var recountTask: Task<Void, Never>?

    public func check(me: String? = nil) async -> [NewMailEvent] {
        guard let (summaries, truncated) = await fetch(me: me) else { return [] }
        return detector.process(summaries, truncated: truncated)
    }

    /// Reloads the unread list and count without deciding what is new.
    public func recount(me: String? = nil) async {
        _ = await fetch(me: me)
    }

    /// The user read or unread a thread in the app: update at once, then confirm from Gmail.
    public func noteChange(threadID: String, unread isUnread: Bool, me: String? = nil, then done: @escaping @MainActor () -> Void = {}) {
        if isUnread {
            detector.acknowledge(threadID) // marked unread by hand: no notification for it
        } else if let i = unread.firstIndex(where: { $0.id == threadID }) {
            unread.remove(at: i)
            unreadCount = max(0, unreadCount - 1)
        }
        recountTask?.cancel()
        recountTask = Task { [weak self] in
            // Lets the label change reach Gmail and coalesces bulk actions.
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            await self?.recount(me: me)
            done()
        }
    }

    private func fetch(me: String?) async -> (summaries: [ThreadSummary], truncated: Bool)? {
        do {
            let page = try await api.listThreads(query: "in:inbox is:unread", pageToken: nil, maxResults: limit)
            let summaries = try await self.summaries.summaries(for: page, me: me, api: api)
            let count = (try? await api.inboxUnreadCount()) ?? summaries.count
            unread = summaries
            unreadCount = count
            return (summaries, page.nextPageToken != nil)
        } catch {
            return nil
        }
    }
}
