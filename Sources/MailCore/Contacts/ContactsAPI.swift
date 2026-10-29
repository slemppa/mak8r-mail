import Foundation

/// Recipients of one sent message.
public struct SentRecipients: Sendable, Equatable {
    public var date: Date
    public var addresses: [MailAddress]

    public init(date: Date, addresses: [MailAddress]) {
        self.date = date
        self.addresses = addresses
    }
}

/// Where the contact book learns addresses: the account's sent mail and its Google contacts.
public protocol ContactsAPI: Sendable {
    /// Ids of sent messages, newest first.
    func sentMessages(pageToken: String?, maxResults: Int) async throws -> (ids: [String], nextPageToken: String?)
    func sentRecipients(messageID: String) async throws -> SentRecipients
    /// Saved contacts and Gmail's "other contacts" (people written to). Needs the contacts scopes;
    /// throws `GmailError.http(403, …)` for a sign-in made before they were requested.
    func googleContacts() async throws -> [MailAddress]
}
