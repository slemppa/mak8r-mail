import Foundation

public struct Draft: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var to: String
    public var cc: String
    public var bcc: String
    public var subject: String
    public var body: String
    public var threadID: String?
    public var inReplyTo: String?
    public var references: String?
    public var attachments: [DraftAttachment]
    public var updatedAt: Date

    public init(id: UUID = UUID(), to: String = "", cc: String = "", bcc: String = "", subject: String = "", body: String = "",
                threadID: String? = nil, inReplyTo: String? = nil, references: String? = nil,
                attachments: [DraftAttachment] = [], updatedAt: Date = Date()) {
        self.id = id
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.body = body
        self.threadID = threadID
        self.inReplyTo = inReplyTo
        self.references = references
        self.attachments = attachments
        self.updatedAt = updatedAt
    }

    public var isEmpty: Bool {
        to.isEmpty && cc.isEmpty && bcc.isEmpty && subject.isEmpty
            && body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty
    }
}

public enum DraftAttachment: Codable, Hashable, Sendable, Identifiable {
    case file(URL)
    case gmail(Attachment)

    public var id: String {
        switch self {
        case .file(let url): "file:\(url.path)"
        case .gmail(let a): "gmail:\(a.id)"
        }
    }

    public var filename: String {
        switch self {
        case .file(let url): url.lastPathComponent
        case .gmail(let a): a.filename
        }
    }
}
