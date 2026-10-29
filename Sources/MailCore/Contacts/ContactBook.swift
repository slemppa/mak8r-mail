import Foundation
import Observation
import os

private let log = Logger(subsystem: "fi.mak8r.mail", category: "contacts")

public struct Contact: Codable, Hashable, Sendable {
    public var name: String?
    public var email: String
    /// Sent messages this address was a recipient of.
    public var sentCount = 0
    public var lastSent: Date?
    /// In the account's Google contacts (saved or "other contacts").
    public var inGoogleContacts = false

    public init(name: String?, email: String) {
        self.name = name
        self.email = email
    }

    public var address: MailAddress { MailAddress(name: name, email: email) }
}

/// Addresses for recipient suggestions, learned from an account's sent mail and Google contacts
/// and kept on disk, so suggestions work at once on launch and offline.
@MainActor @Observable
public final class ContactBook {
    public private(set) var contacts: [String: Contact] = [:]
    /// False once Google refused the contacts (sign-in from before the contacts scopes, or People API off).
    public private(set) var googleContactsAvailable = true

    @ObservationIgnored private let me: String
    @ObservationIgnored private let api: ContactsAPI?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let now: () -> Date
    /// Sent message ids already counted, newest first; harvesting stops at the first of them.
    @ObservationIgnored private var harvestedIDs: [String] = []
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored private var refreshing = false

    /// How many sent messages one harvest reads at most; after the first, only new ones are read.
    public static let harvestLimit = 300
    static let refreshInterval: TimeInterval = 30 * 60

    public init(me: String, api: ContactsAPI?, fileURL: URL?, now: @escaping () -> Date = Date.init) {
        self.me = me.lowercased()
        self.api = api
        self.fileURL = fileURL
        self.now = now
        load()
    }

    public static func url(for email: String) -> URL {
        AppPaths.supportDirectory.appendingPathComponent("contacts-\(email.lowercased()).json")
    }

    // MARK: - Suggestions

    /// Contacts matching what is being typed, best first: a word of the name or the start of the
    /// address or its parts. Addresses in `excluding` (already in the field) are left out.
    public func suggestions(for query: String, excluding: Set<String> = [], limit: Int = 6) -> [MailAddress] {
        let q = Self.fold(query.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        let excluded = Set(excluding.map { $0.lowercased() })
        let at = now()
        return contacts.values
            .filter { $0.email != me && !excluded.contains($0.email) && Self.matches($0, q) }
            .map { ($0, score($0, at: at)) }
            .sorted { a, b in a.1 != b.1 ? a.1 > b.1 : a.0.email < b.0.email }
            .prefix(limit)
            .map(\.0.address)
    }

    private func score(_ c: Contact, at date: Date) -> Double {
        var s = Double(min(c.sentCount, 50))
        if c.inGoogleContacts { s += 3 }
        if let last = c.lastSent {
            let days = max(0, date.timeIntervalSince(last) / 86_400)
            s += 10 / (1 + days / 7) // a week ago counts half of today
        }
        return s
    }

    static func matches(_ c: Contact, _ q: String) -> Bool {
        let email = c.email
        if email.hasPrefix(q) { return true }
        let local = email.split(separator: "@").first.map(String.init) ?? email
        if local.split(whereSeparator: { ".-_+".contains($0) }).contains(where: { $0.hasPrefix(q) }) { return true }
        guard let name = c.name.map(fold), !name.isEmpty else { return false }
        if name.hasPrefix(q) { return true }
        return name.split(whereSeparator: { $0 == " " || $0 == "-" }).contains { $0.hasPrefix(q) }
    }

    /// Lowercase without accents, so "aki" finds "Äkäslompolo" and "ake" finds "Åke".
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: - Learning

    /// Adds the recipients of a message just sent, so they are suggested before the next harvest.
    /// The harvest counts the message itself, so only the date is noted here.
    public func noteSent(to addresses: [MailAddress]) {
        let date = now()
        for address in addresses where address.isValid {
            let key = address.email.lowercased()
            var c = contacts[key] ?? Contact(name: nil, email: key)
            if c.name == nil, let name = address.name, !name.isEmpty { c.name = name }
            c.lastSent = date
            contacts[key] = c
        }
        save()
    }

    /// Reads new sent mail and the Google contacts; at most every 30 minutes unless forced.
    public func refresh(force: Bool = false) async {
        guard let api, !refreshing else { return }
        if !force, let lastRefresh, now().timeIntervalSince(lastRefresh) < Self.refreshInterval { return }
        refreshing = true
        defer { refreshing = false }
        do {
            try await harvestSent(api)
            lastRefresh = now()
        } catch {
            log.error("sent harvest failed: \(String(describing: error), privacy: .public)")
        }
        await loadGoogleContacts(api)
        save()
    }

    private func harvestSent(_ api: ContactsAPI) async throws {
        let known = Set(harvestedIDs)
        var newIDs: [String] = []
        var pageToken: String?
        pages: repeat {
            let page = try await api.sentMessages(pageToken: pageToken, maxResults: 100)
            for id in page.ids {
                if known.contains(id) || newIDs.count >= Self.harvestLimit { break pages }
                newIDs.append(id)
            }
            pageToken = page.nextPageToken
        } while pageToken != nil
        guard !newIDs.isEmpty else { return }

        let results = try await withThrowingTaskGroup(of: SentRecipients?.self) { group in
            var out: [SentRecipients] = []
            var next = 0
            func enqueue() {
                let id = newIDs[next]
                next += 1
                // One unreadable message must not stop the rest.
                group.addTask { try? await api.sentRecipients(messageID: id) }
            }
            for _ in 0..<min(10, newIDs.count) { enqueue() }
            while let result = try await group.next() {
                if let result { out.append(result) }
                if next < newIDs.count { enqueue() }
            }
            return out
        }
        for sent in results {
            for address in sent.addresses where address.isValid {
                let key = address.email.lowercased()
                var c = contacts[key] ?? Contact(name: nil, email: key)
                c.sentCount += 1
                if let name = address.name, !name.isEmpty, !c.inGoogleContacts || c.name == nil { c.name = name }
                if c.lastSent.map({ $0 < sent.date }) ?? true { c.lastSent = sent.date }
                contacts[key] = c
            }
        }
        harvestedIDs = Array((newIDs + harvestedIDs).prefix(1000))
    }

    private func loadGoogleContacts(_ api: ContactsAPI) async {
        let found: [MailAddress]
        do {
            found = try await api.googleContacts()
        } catch GmailError.http(let status, _) where status == 403 {
            googleContactsAvailable = false
            return
        } catch {
            log.error("google contacts failed: \(String(describing: error), privacy: .public)")
            return
        }
        googleContactsAvailable = true
        let keys = Set(found.map { $0.email.lowercased() })
        for key in contacts.keys where contacts[key]?.inGoogleContacts == true && !keys.contains(key) {
            contacts[key]?.inGoogleContacts = false
        }
        for address in found where address.isValid {
            let key = address.email.lowercased()
            var c = contacts[key] ?? Contact(name: nil, email: key)
            c.inGoogleContacts = true
            // The name the user saved beats whatever a mail header said.
            if let name = address.name, !name.isEmpty { c.name = name }
            contacts[key] = c
        }
    }

    // MARK: - Disk

    private struct File: Codable {
        var contacts: [Contact]
        var harvestedIDs: [String]
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        contacts = Dictionary(file.contacts.map { ($0.email, $0) }, uniquingKeysWith: { a, _ in a })
        harvestedIDs = file.harvestedIDs
    }

    private func save() {
        guard let fileURL else { return }
        let file = File(contacts: contacts.values.sorted { $0.email < $1.email }, harvestedIDs: harvestedIDs)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(file).write(to: fileURL, options: .atomic)
        } catch {
            log.error("saving contacts failed: \(String(describing: error), privacy: .public)")
        }
    }
}

/// Helpers for a recipient field holding a comma-separated list, completed at its end.
public enum RecipientInput {
    /// What is being typed: the text after the last separator. Empty right after a separator.
    public static func query(in text: String) -> String {
        text[lastTokenRange(text)].trimmingCharacters(in: .whitespaces)
    }

    /// Addresses already complete in the field, i.e. all but the one being typed.
    public static func completeAddresses(in text: String) -> Set<String> {
        let head = String(text[..<lastTokenRange(text).lowerBound])
        return Set(AddressParser.parseList(head).map { $0.email.lowercased() })
    }

    /// Replaces the address being typed with `address`, ready for the next one.
    public static func complete(_ text: String, with address: MailAddress) -> String {
        let head = String(text[..<lastTokenRange(text).lowerBound])
        let prefix = head.isEmpty || head.hasSuffix(" ") ? head : head + " "
        return prefix + address.formatted + ", "
    }

    /// Range of the text after the last separator outside quotes and angle brackets.
    private static func lastTokenRange(_ text: String) -> Range<String.Index> {
        var start = text.startIndex
        var inQuotes = false, inAngle = false, escaped = false
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if escaped {
                escaped = false
            } else {
                switch c {
                case "\\" where inQuotes: escaped = true
                case "\"": inQuotes.toggle()
                case "<" where !inQuotes: inAngle = true
                case ">" where !inQuotes: inAngle = false
                case "," where !inQuotes && !inAngle, ";" where !inQuotes && !inAngle: start = text.index(after: i)
                default: break
                }
            }
            i = text.index(after: i)
        }
        return start..<text.endIndex
    }
}
