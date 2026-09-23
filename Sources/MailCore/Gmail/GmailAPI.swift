import Foundation

public struct ThreadPage: Sendable, Equatable {
    public var ids: [String]
    public var nextPageToken: String?
    public var estimate: Int

    public init(ids: [String], nextPageToken: String?, estimate: Int) {
        self.ids = ids
        self.nextPageToken = nextPageToken
        self.estimate = estimate
    }
}

public enum GmailError: Error, Equatable, Sendable {
    case http(Int, String)
    case offline
    case decoding
}

public protocol GmailAPI: Sendable {
    func profileEmail() async throws -> String
    func listThreads(query: String, pageToken: String?, maxResults: Int) async throws -> ThreadPage
    func threadSummary(id: String, me: String?) async throws -> ThreadSummary
    func thread(id: String) async throws -> MailThread
    func modify(threadID: String, add: [String], remove: [String]) async throws
    func trash(threadID: String) async throws
    func untrash(threadID: String) async throws
    func send(raw: Data, threadID: String?) async throws
    func attachmentData(messageID: String, attachmentID: String) async throws -> Data
    func inboxUnreadCount() async throws -> Int
    func unreadEstimate(query: String) async throws -> Int
}
