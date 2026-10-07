import Foundation

/// Thread summaries keyed by Gmail's historyId, shared by an account's list and inbox monitor.
/// A threads.get costs 10 quota units, so a refresh fetches only threads that changed.
@MainActor
public final class SummaryCache {
    private struct Entry {
        let version: String
        let me: String?
        let summary: ThreadSummary
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    /// Summaries for the page's threads in page order. Fetches at most 10 at a time and stops
    /// starting new fetches once `isCurrent` turns false; the caller then discards the result.
    public func summaries(for page: ThreadPage, me: String?, api: GmailAPI,
                          isCurrent: @escaping @MainActor () -> Bool = { true }) async throws -> [ThreadSummary] {
        var results = [ThreadSummary?](repeating: nil, count: page.ids.count)
        var missing: [Int] = []
        for (i, id) in page.ids.enumerated() {
            if let version = page.versions[id], let entry = entries[id], entry.version == version, entry.me == me {
                results[i] = entry.summary
            } else {
                missing.append(i)
            }
        }
        let fetched = try await withThrowingTaskGroup(of: (Int, ThreadSummary).self) { group in
            var out: [(Int, ThreadSummary)] = []
            var next = 0
            func enqueue() {
                let i = missing[next]
                next += 1
                let id = page.ids[i]
                group.addTask { (i, try await api.threadSummary(id: id, me: me)) }
            }
            for _ in 0..<min(10, missing.count) { enqueue() }
            while let result = try await group.next() {
                out.append(result)
                if next < missing.count, isCurrent() { enqueue() }
            }
            return out
        }
        for (i, summary) in fetched {
            results[i] = summary
            if let version = page.versions[summary.id] {
                entries[summary.id] = Entry(version: version, me: me, summary: summary)
            }
        }
        return results.compactMap { $0 }
    }
}
