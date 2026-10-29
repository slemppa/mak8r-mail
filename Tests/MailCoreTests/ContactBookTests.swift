import Foundation
import Synchronization
import Testing
@testable import MailCore

final class FakeContacts: ContactsAPI {
    struct State {
        var sent: [String] = []                      // newest first
        var recipients: [String: SentRecipients] = [:]
        var google: Result<[MailAddress], GmailError> = .success([])
        var fetched: [String] = []
    }

    let state = Mutex(State())

    func sentMessages(pageToken: String?, maxResults: Int) async throws -> (ids: [String], nextPageToken: String?) {
        let all = state.withLock { $0.sent }
        let offset = pageToken.flatMap(Int.init) ?? 0
        let slice = Array(all.dropFirst(offset).prefix(maxResults))
        return (slice, offset + slice.count < all.count ? String(offset + slice.count) : nil)
    }

    func sentRecipients(messageID: String) async throws -> SentRecipients {
        try state.withLock { s in
            s.fetched.append(messageID)
            guard let r = s.recipients[messageID] else { throw GmailError.http(404, messageID) }
            return r
        }
    }

    func googleContacts() async throws -> [MailAddress] {
        try state.withLock { $0.google }.get()
    }

    func addSent(_ id: String, _ addresses: [MailAddress], daysAgo: Double = 0, now: Date) {
        state.withLock { s in
            s.sent.insert(id, at: 0)
            s.recipients[id] = SentRecipients(date: now.addingTimeInterval(-daysAgo * 86_400), addresses: addresses)
        }
    }
}

@MainActor @Suite struct ContactBookTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let api = FakeContacts()

    func book(_ url: URL? = nil) -> ContactBook {
        let now = self.now
        return ContactBook(me: "sami.kiias@gmail.com", api: api, fileURL: url, now: { now })
    }

    func addr(_ name: String?, _ email: String) -> MailAddress { MailAddress(name: name, email: email) }

    @Test func learnsRecipientsOfSentMail() async {
        api.addSent("m1", [addr("Matti Mäkinen", "matti@firma.fi"), addr(nil, "info@kauppa.fi")], now: now)
        let book = book()
        await book.refresh()
        #expect(book.suggestions(for: "mat") == [addr("Matti Mäkinen", "matti@firma.fi")])
        #expect(book.suggestions(for: "mäk") == [addr("Matti Mäkinen", "matti@firma.fi")])
        #expect(book.suggestions(for: "info") == [addr(nil, "info@kauppa.fi")])
        #expect(book.suggestions(for: "") == [])
    }

    @Test func matchesNameWordsAndAddressPartsIgnoringAccents() async {
        api.addSent("m1", [addr("Åke Öberg", "ake.oberg@x.se")], now: now)
        let book = book()
        await book.refresh()
        #expect(book.suggestions(for: "ake").count == 1)
        #expect(book.suggestions(for: "Öber").count == 1)
        #expect(book.suggestions(for: "oberg").count == 1)
        #expect(book.suggestions(for: "berg").isEmpty)
    }

    @Test func frequentAndRecentRankFirstAndMeAndExcludedAreLeftOut() async {
        api.addSent("m1", [addr("Anna Old", "anna.old@x.fi")], daysAgo: 200, now: now)
        api.addSent("m2", [addr("Anna New", "anna.new@x.fi"), addr("Sami", "sami.kiias@gmail.com")], daysAgo: 1, now: now)
        api.addSent("m3", [addr("Anna New", "anna.new@x.fi")], daysAgo: 0, now: now)
        let book = book()
        await book.refresh()
        #expect(book.suggestions(for: "anna").map(\.email) == ["anna.new@x.fi", "anna.old@x.fi"])
        #expect(book.suggestions(for: "sami").isEmpty)
        #expect(book.suggestions(for: "anna", excluding: ["ANNA.NEW@x.fi"]).map(\.email) == ["anna.old@x.fi"])
    }

    @Test func laterHarvestsReadOnlyNewMessages() async {
        api.addSent("m1", [addr(nil, "a@x.fi")], now: now)
        let book = book()
        await book.refresh()
        api.addSent("m2", [addr(nil, "b@x.fi")], now: now)
        await book.refresh(force: true)
        #expect(api.state.withLock { $0.fetched } == ["m1", "m2"])
        #expect(book.contacts["a@x.fi"]?.sentCount == 1)
        #expect(book.suggestions(for: "b").count == 1)
    }

    @Test func refreshWaitsHalfAnHourUnlessForced() async {
        let book = book()
        await book.refresh()
        api.addSent("m1", [addr(nil, "a@x.fi")], now: now)
        await book.refresh()
        #expect(book.suggestions(for: "a").isEmpty)
        await book.refresh(force: true)
        #expect(book.suggestions(for: "a").count == 1)
    }

    @Test func googleContactsAddNamesAndRefusalIsRemembered() async {
        api.addSent("m1", [addr("matti", "matti@firma.fi")], now: now)
        api.state.withLock { $0.google = .success([addr("Matti Mäkinen", "matti@firma.fi"), addr("Liisa", "liisa@x.fi")]) }
        let book = book()
        await book.refresh()
        #expect(book.suggestions(for: "liisa") == [addr("Liisa", "liisa@x.fi")])
        #expect(book.suggestions(for: "matti") == [addr("Matti Mäkinen", "matti@firma.fi")])
        #expect(book.googleContactsAvailable)

        api.state.withLock { $0.google = .failure(.http(403, "insufficient scope")) }
        await book.refresh(force: true)
        #expect(!book.googleContactsAvailable)
        #expect(book.suggestions(for: "liisa").count == 1) // kept from before
    }

    @Test func noteSentSuggestsAtOnceWithoutCountingTwice() async {
        let book = book()
        book.noteSent(to: [addr("Uusi Ihminen", "uusi@x.fi"), addr(nil, "not an address")])
        #expect(book.suggestions(for: "uusi") == [addr("Uusi Ihminen", "uusi@x.fi")])
        api.addSent("m1", [addr("Uusi Ihminen", "uusi@x.fi")], now: now)
        await book.refresh()
        #expect(book.contacts["uusi@x.fi"]?.sentCount == 1)
    }

    @Test func survivesRestart() async {
        let url = makeTempDir().appendingPathComponent("contacts.json")
        api.addSent("m1", [addr("Matti", "matti@x.fi")], now: now)
        await book(url).refresh()
        let reopened = ContactBook(me: "sami.kiias@gmail.com", api: nil, fileURL: url)
        #expect(reopened.suggestions(for: "matti") == [addr("Matti", "matti@x.fi")])
    }
}

@Suite struct RecipientInputTests {
    @Test func queryIsTheAddressBeingTyped() {
        #expect(RecipientInput.query(in: "mat") == "mat")
        #expect(RecipientInput.query(in: "a@x.fi, li") == "li")
        #expect(RecipientInput.query(in: "a@x.fi, ") == "")
        #expect(RecipientInput.query(in: "\"Mäki, Matti\" <m@x.fi>; ka") == "ka")
        #expect(RecipientInput.query(in: "\"Mäki, Ma") == "\"Mäki, Ma")
    }

    @Test func completeReplacesTheTypedPart() {
        let matti = MailAddress(name: "Matti Mäkinen", email: "matti@x.fi")
        #expect(RecipientInput.complete("mat", with: matti) == "Matti Mäkinen <matti@x.fi>, ")
        #expect(RecipientInput.complete("a@x.fi, mat", with: matti) == "a@x.fi, Matti Mäkinen <matti@x.fi>, ")
        #expect(RecipientInput.complete("a@x.fi,mat", with: matti) == "a@x.fi, Matti Mäkinen <matti@x.fi>, ")
    }

    @Test func completeAddressesSkipTheTypedPart() {
        #expect(RecipientInput.completeAddresses(in: "A@x.fi, Matti <m@x.fi>, b@") == ["a@x.fi", "m@x.fi"])
        #expect(RecipientInput.completeAddresses(in: "b@") == [])
    }
}

@Suite struct LiveContactsTests {
    func client(_ transport: StubTransport) -> LiveGmailClient {
        LiveGmailClient(auth: FakeTokens(), transport: transport, retry: RetryPolicy(delays: [], sleep: { _ in }))
    }

    @Test func sentRecipientsReadsToCcAndBcc() async throws {
        let transport = StubTransport { _ in
            (200, json(["id": "m1", "threadId": "t1", "internalDate": "1800000000000", "payload": ["headers": [
                ["name": "To", "value": "Matti <m@x.fi>, l@x.fi"],
                ["name": "Cc", "value": "c@x.fi"],
                ["name": "Bcc", "value": "b@x.fi"],
            ]]]))
        }
        let sent = try await client(transport).sentRecipients(messageID: "m1")
        #expect(sent.addresses.map(\.email) == ["m@x.fi", "l@x.fi", "c@x.fi", "b@x.fi"])
        #expect(sent.date == Date(timeIntervalSince1970: 1_800_000_000))
        let url = transport.requests[0].url!
        #expect(url.path == "/gmail/v1/users/me/messages/m1")
        #expect(url.query?.contains("format=metadata") == true)
    }

    @Test func sentMessagesListsInSent() async throws {
        let transport = StubTransport { _ in (200, json(["messages": [["id": "a", "threadId": "t"]], "nextPageToken": "n"])) }
        let page = try await client(transport).sentMessages(pageToken: nil, maxResults: 100)
        #expect(page.ids == ["a"] && page.nextPageToken == "n")
        #expect(transport.requests[0].url?.query?.contains("q=in:sent") == true)
    }

    @Test func googleContactsPagesBothLists() async throws {
        let transport = StubTransport { r in
            let url = r.url!.absoluteString
            if url.contains("connections"), !url.contains("pageToken") {
                return (200, json(["connections": [["names": [["displayName": "Matti"]], "emailAddresses": [["value": "m@x.fi"], ["value": "m2@x.fi"]]]], "nextPageToken": "p2"]))
            }
            if url.contains("connections") { return (200, json(["connections": [["emailAddresses": [["value": "n@x.fi"]]]]])) }
            return (200, json(["otherContacts": [["names": [["displayName": "Liisa"]], "emailAddresses": [["value": "l@x.fi"]]]]]))
        }
        let found = try await client(transport).googleContacts()
        #expect(found == [
            MailAddress(name: "Matti", email: "m@x.fi"), MailAddress(name: "Matti", email: "m2@x.fi"),
            MailAddress(name: nil, email: "n@x.fi"), MailAddress(name: "Liisa", email: "l@x.fi"),
        ])
        #expect(transport.requests.allSatisfy { $0.url?.host == "people.googleapis.com" })
    }

    @Test func oneRefusedListStillGivesTheOther() async throws {
        let transport = StubTransport { r in
            r.url!.absoluteString.contains("otherContacts") ? (403, Data("{}".utf8)) : (200, json(["connections": [["emailAddresses": [["value": "m@x.fi"]]]]]))
        }
        #expect(try await client(transport).googleContacts().map(\.email) == ["m@x.fi"])
    }

    @Test func bothRefusedThrows403() async {
        let transport = StubTransport { _ in (403, Data("{}".utf8)) }
        await #expect(throws: GmailError.http(403, "{}")) { try await client(transport).googleContacts() }
    }
}
