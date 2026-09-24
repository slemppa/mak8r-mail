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
    private var seen: Set<String>?
    public let maxIndividual: Int

    public init(maxIndividual: Int = 3) {
        self.maxIndividual = maxIndividual
    }

    public mutating func process(_ unread: [ThreadSummary]) -> [NewMailEvent] {
        let ids = Set(unread.map(\.id))
        defer { seen = ids } // a thread read in between and unread again counts as new
        guard let seen else { return [] }
        let fresh = unread.filter { !seen.contains($0.id) }
        if fresh.count > maxIndividual { return [.summary(count: fresh.count)] }
        return fresh.map { .single($0) }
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

    public init(api: GmailAPI, limit: Int = 20) {
        self.api = api
        self.limit = limit
    }

    public func check(me: String? = nil) async -> [NewMailEvent] {
        do {
            let page = try await api.listThreads(query: "in:inbox is:unread", pageToken: nil, maxResults: limit)
            var summaries: [ThreadSummary] = []
            for id in page.ids {
                summaries.append(try await api.threadSummary(id: id, me: me))
            }
            let count = (try? await api.inboxUnreadCount()) ?? summaries.count
            unread = summaries
            unreadCount = count
            return detector.process(summaries)
        } catch {
            return []
        }
    }
}
