import Foundation
import Synchronization

/// Adds up Gmail quota units per minute so the log shows what uses the per-user quota
/// (15 000 units/min, shared by every client of the same Google Cloud project).
final class QuotaMeter: Sendable {
    private struct Window {
        var start: Date?
        var units = 0
        var calls: [String: Int] = [:]
    }

    private let window = Mutex(Window())

    /// Gmail's documented cost of the calls this app makes; unknown calls count as 5.
    static func cost(method: String, path: String) -> (String, Int) {
        let parts = path.split(separator: "/").map(String.init)
        guard let me = parts.firstIndex(of: "me") else { return ("other", 5) }
        let rest = Array(parts[(me + 1)...])
        switch (method, rest.first, rest.count) {
        case ("GET", "profile", _): return ("getProfile", 1)
        case ("GET", "threads", 1): return ("threads.list", 10)
        case ("GET", "threads", 2): return ("threads.get", 10)
        case ("POST", "threads", 3): return ("threads.\(rest[2])", 10)
        case ("POST", "messages", _) where rest.last == "send": return ("messages.send", 100)
        case ("GET", "messages", _) where rest.contains("attachments"): return ("attachments.get", 5)
        case ("GET", "messages", 1): return ("messages.list", 5)
        case ("GET", "messages", 2): return ("messages.get", 5)
        case ("GET", "labels", _): return ("labels.get", 1)
        case ("GET", "settings", _): return ("settings.get", 1)
        default: return ("other", 5)
        }
    }

    /// Counts a call; returns a summary of the previous minute once it is over.
    func record(_ kind: String, units: Int, at now: Date = Date()) -> String? {
        window.withLock { w in
            var report: String?
            if let start = w.start, now.timeIntervalSince(start) >= 60 {
                let calls = w.calls.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)×" }.joined(separator: ", ")
                report = "\(w.units) units/min: \(calls)"
                w = Window()
            }
            if w.start == nil { w.start = now }
            w.units += units
            w.calls[kind, default: 0] += 1
            return report
        }
    }
}
