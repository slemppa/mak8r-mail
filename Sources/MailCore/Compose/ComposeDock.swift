import Foundation
import Observation

/// The in-window composer: at most one message at a time, shown as a bottom-right card,
/// minimized to its title bar, or expanded into a side peek.
@MainActor @Observable
public final class ComposeDock {
    public enum Mode: Equatable, Sendable { case card, minimized, peek }

    public private(set) var current: ComposeSession?
    public var mode: Mode = .card
    /// Messages waiting for the open one to close (failed sends), oldest first.
    public private(set) var queued: [ComposeSession] = []
    /// A send failed after its message was closed or replaced; the view that sent it is gone.
    @ObservationIgnored public var onDetachedFailure: ((ComposeSession, Error) -> Void)?

    public init() {}

    /// Shows `session`; a message already open is closed first (kept as a draft if edited).
    public func present(_ session: ComposeSession) {
        current?.close()
        current = session
        mode = .card
    }

    /// Shows `session` now if nothing is open, otherwise once the open message closes,
    /// so it never replaces what the user is writing. Returns whether it is showing.
    @discardableResult
    public func presentWhenFree(_ session: ComposeSession) -> Bool {
        guard current != nil else {
            current = session
            mode = .card
            return true
        }
        if current !== session, !queued.contains(where: { $0 === session }) { queued.append(session) }
        return false
    }

    public func dismiss() {
        current?.close()
        showNext()
    }

    public func discard() {
        current?.discard()
        showNext()
    }

    /// Sends the open message. If it fails after the message was closed or replaced, the error
    /// goes to `onDetachedFailure` instead of being thrown to a view that no longer shows it.
    public func send() async throws {
        guard let session = current else { return }
        do {
            try await session.send()
        } catch {
            guard current === session else {
                onDetachedFailure?(session, error)
                return
            }
            throw error
        }
        if current === session { showNext() }
    }

    private func showNext() {
        current = queued.isEmpty ? nil : queued.removeFirst()
        mode = .card
    }
}
