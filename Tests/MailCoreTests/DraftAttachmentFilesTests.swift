import Foundation
import Testing
@testable import MailCore

@MainActor
@Suite struct DraftAttachmentFilesTests {
    let root = makeTempDir()
    var drafts: DraftStore { DraftStore(directory: root.appendingPathComponent("drafts")) }

    /// Copies a file into the draft's outgoing directory the way the iOS composer does.
    func attachedCopy(for id: UUID, named name: String = "kuva.png") throws -> URL {
        let dir = drafts.attachmentDirectory(for: id).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try Data([0x89]).write(to: url)
        return url
    }

    @Test func outgoingDirectoryIsNextToDrafts() {
        #expect(drafts.outgoingDirectory == root.appendingPathComponent("outgoing", isDirectory: true))
    }

    @Test func attachmentInAMovedContainerIsFoundAgain() throws {
        let id = UUID()
        let copy = try attachedCopy(for: id)
        let parts = copy.pathComponents.suffix(4) // outgoing/<draft>/<uuid>/kuva.png
        let old = URL(fileURLWithPath: "/var/mobile/Containers/Data/Application/OLD/Library/Application Support/Mak8rMail")
            .appendingPathComponent(parts.joined(separator: "/"))
        try drafts.save(Draft(id: id, to: "a@b.fi", attachments: [.file(old)]))
        #expect(drafts.all().first?.attachments == [.file(copy)])
    }

    @Test func otherFilesAreLeftAsTheyAre() throws {
        let picked = URL(fileURLWithPath: "/Users/someone/Desktop/missing.pdf")
        let existing = try attachedCopy(for: UUID())
        try drafts.save(Draft(to: "a@b.fi", attachments: [.file(picked), .file(existing)]))
        #expect(drafts.all().first?.attachments == [.file(picked), .file(existing)])
    }

    @Test func deleteRemovesAttachmentCopies() throws {
        let draft = Draft(to: "a@b.fi")
        try drafts.save(draft)
        _ = try attachedCopy(for: draft.id)
        let other = try attachedCopy(for: UUID())
        drafts.delete(id: draft.id)
        #expect(drafts.all().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: drafts.attachmentDirectory(for: draft.id).path))
        #expect(FileManager.default.fileExists(atPath: other.path))
    }

    @Test func copiesStayUntilGmailAcceptsTheMessage() async throws {
        let api = FakeGmail()
        let controller = ComposeController(api: api, drafts: drafts)
        let id = UUID()
        let draft = Draft(id: id, to: "a@b.fi", attachments: [.file(try attachedCopy(for: id))])
        try drafts.save(draft)
        api.update { $0.failing.insert("send") }
        await #expect(throws: (any Error).self) { try await controller.send(draft, from: "me@x.fi") }
        #expect(FileManager.default.fileExists(atPath: drafts.attachmentDirectory(for: id).path))
        api.update { $0.failing.remove("send") }
        try await controller.send(draft, from: "me@x.fi")
        #expect(!FileManager.default.fileExists(atPath: drafts.attachmentDirectory(for: id).path))
    }

    @Test func discardRemovesCopies() throws {
        let id = UUID()
        let session = ComposeSession(draft: Draft(id: id, to: "a@b.fi"), store: drafts) { _ in }
        session.draft.attachments = [.file(try attachedCopy(for: id))]
        session.autosave()
        session.discard()
        #expect(!FileManager.default.fileExists(atPath: drafts.attachmentDirectory(for: id).path))
    }
}
