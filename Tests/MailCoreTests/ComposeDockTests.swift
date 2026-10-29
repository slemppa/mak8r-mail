import Foundation
import Testing
@testable import MailCore

@MainActor
@Suite struct ComposeDockTests {
    let drafts = DraftStore(directory: makeTempDir())

    func session(_ body: String = "") -> ComposeSession {
        ComposeSession(draft: Draft(to: "a@b.fi", body: body), store: drafts) { _ in }
    }

    @Test func presentShowsCard() {
        let dock = ComposeDock()
        let s = session()
        dock.present(s)
        #expect(dock.current === s)
        #expect(dock.mode == .card)
    }

    @Test func presentingAnotherSavesTheEditedOne() {
        let dock = ComposeDock()
        let first = session()
        dock.present(first)
        first.draft.body = "kesken"
        dock.present(session())
        #expect(drafts.all().map(\.body) == ["kesken"])
    }

    @Test func minimizeAndExpandKeepTheSession() {
        let dock = ComposeDock()
        let s = session()
        dock.present(s)
        dock.mode = .minimized
        #expect(dock.current === s)
        dock.mode = .peek
        #expect(dock.current === s)
    }

    @Test func dismissClosesSession() {
        let dock = ComposeDock()
        let s = session()
        dock.present(s)
        s.draft.body = "talteen"
        dock.dismiss()
        #expect(dock.current == nil)
        #expect(drafts.all().map(\.body) == ["talteen"])
    }

    @Test func sentSessionIsRemovedWithoutSaving() async throws {
        let dock = ComposeDock()
        let s = session()
        dock.present(s)
        s.draft.body = "lähtee"
        try await dock.send()
        #expect(dock.current == nil)
    }

    @Test func discardDeletesDraft() {
        let dock = ComposeDock()
        let s = session()
        dock.present(s)
        s.draft.body = "pois"
        s.autosave()
        dock.discard()
        #expect(dock.current == nil)
        #expect(drafts.all().isEmpty)
    }

    @Test func failedSendWaitsForTheOpenMessage() {
        let dock = ComposeDock()
        let writing = session()
        dock.present(writing)
        writing.draft.body = "kesken"
        let failed = session("epäonnistui")
        #expect(!dock.presentWhenFree(failed))
        #expect(dock.current === writing)
        dock.dismiss()
        #expect(dock.current === failed)
        dock.dismiss()
        #expect(dock.current == nil)
    }

    @Test func presentWhenFreeShowsAtOnceIfNothingIsOpen() {
        let dock = ComposeDock()
        let failed = session()
        #expect(dock.presentWhenFree(failed))
        #expect(dock.current === failed)
    }

    @Test func failureAfterDismissIsReported() async throws {
        let dock = ComposeDock()
        let gate = AsyncStream<Void>.makeStream()
        let s = ComposeSession(draft: Draft(to: "a@b.fi", body: "x"), store: drafts) { _ in
            for await _ in gate.stream {}
            throw GmailError.offline
        }
        var reported: ComposeSession?
        dock.onDetachedFailure = { session, _ in reported = session }
        dock.present(s)
        let sending = Task { try await dock.send() }
        while s.state != .sending { await Task.yield() }
        dock.dismiss()
        gate.continuation.finish()
        try await sending.value
        #expect(reported === s)
        #expect(s.state == .editing)
        #expect(drafts.all().map(\.body) == ["x"])
    }
}
