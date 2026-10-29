import Foundation

extension LiveGmailClient: ContactsAPI {
    static let peopleBase = URL(string: "https://people.googleapis.com/v1")!

    public func sentMessages(pageToken: String?, maxResults: Int) async throws -> (ids: [String], nextPageToken: String?) {
        var items = [URLQueryItem(name: "q", value: "in:sent"), URLQueryItem(name: "maxResults", value: String(maxResults))]
        if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        let dto = try await get(MessageListDTO.self, request(url: Self.base.appendingPathComponent("messages"), items))
        return (dto.messages?.map(\.id) ?? [], dto.nextPageToken)
    }

    public func sentRecipients(messageID: String) async throws -> SentRecipients {
        let items = [URLQueryItem(name: "format", value: "metadata")]
            + ["To", "Cc", "Bcc"].map { URLQueryItem(name: "metadataHeaders", value: $0) }
        let dto = try await get(GmailMessageDTO.self, request(url: Self.base.appendingPathComponent("messages/\(messageID)"), items))
        let message = MessageParser.message(dto)
        let bcc = dto.payload?.header("Bcc").map(AddressParser.parseList) ?? []
        return SentRecipients(date: message.date, addresses: message.to + message.cc + bcc)
    }

    public func googleContacts() async throws -> [MailAddress] {
        // The two lists need separate scopes; one refused still leaves the other.
        var out: [MailAddress] = []
        var refused: Error?
        let lists: [(String, KeyPath<PeopleListDTO, [PeopleListDTO.Person]?>, String)] = [
            ("people/me/connections", \.connections, "personFields"),
            ("otherContacts", \.otherContacts, "readMask"),
        ]
        for (path, field, mask) in lists {
            do {
                out += try await people(path: path, field: field, mask: mask)
            } catch GmailError.http(let status, let body) where status == 403 {
                refused = GmailError.http(status, body)
            }
        }
        if out.isEmpty, let refused { throw refused }
        return out
    }

    private func people(path: String, field: KeyPath<PeopleListDTO, [PeopleListDTO.Person]?>, mask: String) async throws -> [MailAddress] {
        var out: [MailAddress] = []
        var pageToken: String?
        repeat {
            var items = [URLQueryItem(name: mask, value: "names,emailAddresses"), URLQueryItem(name: "pageSize", value: "1000")]
            if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            let dto = try await get(PeopleListDTO.self, request(url: Self.peopleBase.appendingPathComponent(path), items))
            for person in dto[keyPath: field] ?? [] {
                let name = person.names?.first?.displayName
                for email in person.emailAddresses ?? [] {
                    out.append(MailAddress(name: name, email: email.value))
                }
            }
            pageToken = dto.nextPageToken
        } while pageToken != nil
        return out
    }
}

struct MessageListDTO: Codable, Sendable {
    struct Ref: Codable, Sendable { var id: String }
    var messages: [Ref]?
    var nextPageToken: String?
}

struct PeopleListDTO: Codable, Sendable {
    struct Person: Codable, Sendable {
        struct Name: Codable, Sendable { var displayName: String? }
        struct Email: Codable, Sendable { var value: String }
        var names: [Name]?
        var emailAddresses: [Email]?
    }
    var connections: [Person]?
    var otherContacts: [Person]?
    var nextPageToken: String?
}
