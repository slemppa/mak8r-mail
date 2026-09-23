import Foundation
import Testing
@testable import MailCore

@Suite struct ViewsConfigStoreTests {
    @Test func missingFileWritesDefaults() throws {
        let url = makeTempDir().appendingPathComponent("sub/views.json")
        let store = ViewsConfigStore(fileURL: url)
        let views = store.load()
        #expect(views.map(\.name) == ["Inbox", "Tärkeät", "Uutiskirjeet", "Tähdellä", "Lähetetyt", "Kaikki"])
        #expect(views.map(\.query) == [
            "in:inbox",
            "in:inbox is:important -category:promotions -category:social",
            "category:promotions OR category:updates",
            "is:starred",
            "in:sent",
            "in:anywhere -in:trash -in:spam",
        ])
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(store.load() == views) // stable ids once written
    }

    @Test func roundtrip() throws {
        let store = ViewsConfigStore(fileURL: makeTempDir().appendingPathComponent("views.json"))
        let views = [MailView(name: "Työ", query: "label:work")]
        try store.save(views)
        #expect(store.load() == views)
    }

    @Test func corruptFileFallsBackAndKeepsBackup() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("views.json")
        try Data("{ not json".utf8).write(to: url)
        let views = ViewsConfigStore(fileURL: url).load()
        #expect(views.count == 6)
        let backup = dir.appendingPathComponent("views.json.broken")
        #expect(try String(contentsOf: backup, encoding: .utf8) == "{ not json")
    }
}

@Suite struct DraftStoreTests {
    @Test func saveListDelete() throws {
        let store = DraftStore(directory: makeTempDir())
        let older = Draft(subject: "vanha", updatedAt: Date(timeIntervalSince1970: 100))
        let newer = Draft(subject: "uusi", updatedAt: Date(timeIntervalSince1970: 200))
        try store.save(older)
        try store.save(newer)
        #expect(store.all().map(\.subject) == ["uusi", "vanha"])
        store.delete(id: newer.id)
        #expect(store.all().map(\.subject) == ["vanha"])
    }

    @Test func saveOverwritesSameID() throws {
        let store = DraftStore(directory: makeTempDir())
        var d = Draft(subject: "a")
        try store.save(d)
        d.subject = "b"
        try store.save(d)
        #expect(store.all().map(\.subject) == ["b"])
    }

    @Test func corruptDraftIsSkipped() throws {
        let dir = makeTempDir()
        let store = DraftStore(directory: dir)
        try store.save(Draft(subject: "ok"))
        try Data("garbage".utf8).write(to: dir.appendingPathComponent("\(UUID().uuidString).json"))
        #expect(store.all().map(\.subject) == ["ok"])
    }

    @Test func missingDirectoryGivesEmptyList() {
        let store = DraftStore(directory: makeTempDir().appendingPathComponent("nope"))
        #expect(store.all().isEmpty)
    }

    @Test func draftWithAttachmentsRoundtrips() throws {
        let store = DraftStore(directory: makeTempDir())
        let d = Draft(to: "a@b.fi", attachments: [
            .file(URL(fileURLWithPath: "/tmp/x.pdf")),
            .gmail(Attachment(messageID: "m", partID: "1", attachmentID: "a", filename: "y.pdf", mimeType: "application/pdf", size: 3)),
        ])
        try store.save(d)
        #expect(store.all().first?.attachments == d.attachments)
    }
}
