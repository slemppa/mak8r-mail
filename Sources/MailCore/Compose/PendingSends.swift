import Foundation
import Observation

/// Holds sent messages for a few seconds so they can be taken back ("Lähetetään… Peru").
/// Gmail has no undo-send; the delay is local. The draft file stays on disk until the
/// send succeeds (ComposeController deletes it), so a failure or crash loses nothing.
@MainActor @Observable
public final class PendingSends {
    public struct Item: Identifiable, Sendable {
        public var id: UUID { draft.id }
        public let draft: Draft
        public let deadline: Date
    }

    public private(set) var items: [Item] = []

    @ObservationIgnored private var timers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let send: @MainActor (Draft) async throws -> Void
    @ObservationIgnored private let onFailure: @MainActor (Draft, Error) -> Void

    public init(sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                send: @escaping @MainActor (Draft) async throws -> Void,
                onFailure: @escaping @MainActor (Draft, Error) -> Void) {
        self.sleep = sleep
        self.send = send
        self.onFailure = onFailure
    }

    public func enqueue(_ draft: Draft, delaySeconds: Int) async throws {
        guard delaySeconds > 0 else {
            try await send(draft)
            return
        }
        items.append(Item(draft: draft, deadline: Date().addingTimeInterval(TimeInterval(delaySeconds))))
        let sleep = self.sleep
        timers[draft.id] = Task { [weak self] in
            do { try await sleep(.seconds(delaySeconds)) } catch { return }
            await self?.deliver(draft.id)
        }
    }

    /// Takes the message back if it has not gone yet.
    public func cancel(id: UUID) -> Draft? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        timers.removeValue(forKey: id)?.cancel()
        return items.remove(at: index).draft
    }

    /// Sends everything still waiting, now (on quit).
    public func flush() async {
        for item in items {
            timers.removeValue(forKey: item.id)?.cancel()
        }
        for id in items.map(\.id) {
            await deliver(id)
        }
    }

    /// Waits for running timers (tests).
    public func settle() async {
        for task in timers.values { await task.value }
    }

    private func deliver(_ id: UUID) async {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let draft = items.remove(at: index).draft
        timers.removeValue(forKey: id)
        do {
            try await send(draft)
        } catch {
            onFailure(draft, error)
        }
    }
}
