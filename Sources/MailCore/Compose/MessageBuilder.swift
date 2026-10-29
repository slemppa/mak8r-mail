import Foundation

public struct OutgoingAttachment: Sendable, Hashable {
    public var filename: String
    public var mimeType: String
    public var data: Data

    public init(filename: String, mimeType: String, data: Data) {
        self.filename = filename
        self.mimeType = mimeType
        self.data = data
    }
}

public struct OutgoingMessage: Sendable {
    public var from: MailAddress
    public var to: [MailAddress]
    public var cc: [MailAddress]
    public var bcc: [MailAddress]
    public var subject: String
    public var body: String
    public var inReplyTo: String?
    public var references: String?
    public var attachments: [OutgoingAttachment]
    public var date: Date

    public init(from: MailAddress, to: [MailAddress], cc: [MailAddress] = [], bcc: [MailAddress] = [], subject: String, body: String,
                inReplyTo: String? = nil, references: String? = nil, attachments: [OutgoingAttachment] = [], date: Date = Date()) {
        self.from = from
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.body = body
        self.inReplyTo = inReplyTo
        self.references = references
        self.attachments = attachments
        self.date = date
    }
}

/// Builds an RFC 5322 message with CRLF line endings.
public enum MessageBuilder {
    public static let maxRawSize = 35 * 1024 * 1024

    public static func build(_ m: OutgoingMessage, boundary: String = "mak8r-\(UUID().uuidString)") -> Data {
        var headers: [String] = []
        func add(_ name: String, _ value: String) { headers.append(fold("\(name): \(clean(value))")) }
        add("From", m.from.rfc5322)
        if !m.to.isEmpty { add("To", list(m.to)) }
        if !m.cc.isEmpty { add("Cc", list(m.cc)) }
        if !m.bcc.isEmpty { add("Bcc", list(m.bcc)) }
        add("Subject", EncodedWords.encode(clean(m.subject)))
        add("Date", rfc2822Date(m.date))
        let domain = m.from.email.split(separator: "@").last.map(String.init) ?? "localhost"
        add("Message-ID", "<\(UUID().uuidString)@\(domain)>")
        if let inReplyTo = m.inReplyTo { add("In-Reply-To", inReplyTo) }
        if let references = m.references { add("References", references) }
        add("MIME-Version", "1.0")

        let textPart = [
            "Content-Type: text/plain; charset=utf-8",
            "Content-Transfer-Encoding: base64",
            "",
            base64Lines(Data(normalizeNewlines(m.body).utf8)),
        ].joined(separator: "\r\n")

        var out: String
        if m.attachments.isEmpty {
            out = headers.joined(separator: "\r\n") + "\r\n" + textPart + "\r\n"
        } else {
            headers.append("Content-Type: multipart/mixed; boundary=\"\(boundary)\"")
            var parts = [textPart]
            for a in m.attachments {
                let name = EncodedWords.encode(clean(a.filename)).replacingOccurrences(of: "\"", with: "")
                parts.append([
                    fold("Content-Type: \(clean(a.mimeType)); name=\"\(name)\""),
                    fold("Content-Disposition: attachment; filename=\"\(name)\""),
                    "Content-Transfer-Encoding: base64",
                    "",
                    base64Lines(a.data),
                ].joined(separator: "\r\n"))
            }
            out = headers.joined(separator: "\r\n") + "\r\n\r\n"
            for p in parts { out += "--\(boundary)\r\n\(p)\r\n" }
            out += "--\(boundary)--\r\n"
        }
        return Data(out.utf8)
    }

    /// Header values come partly from received mail; a CR/LF or other control character there
    /// would let a sender inject headers (e.g. a hidden Bcc) into our reply.
    static func clean(_ value: String) -> String {
        String(value.unicodeScalars.map { $0.value < 0x20 || $0.value == 0x7F ? " " : Character($0) })
    }

    /// Folds a header line at its existing spaces to stay within 78 characters where it can
    /// (RFC 5322 §2.2.3). Only a CRLF is inserted before a space, so the value is unchanged once unfolded.
    static func fold(_ line: String, limit: Int = 78) -> String {
        var lines: [String] = []
        var current = ""
        for (i, token) in line.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
            if i == 0 {
                current = String(token)
            } else if current.utf8.count + 1 + token.utf8.count <= limit || current.allSatisfy({ $0 == " " }) {
                current += " " + token
            } else {
                lines.append(current)
                current = " " + token
            }
        }
        lines.append(current)
        return lines.joined(separator: "\r\n")
    }

    private static func list(_ addresses: [MailAddress]) -> String {
        addresses.map(\.rfc5322).joined(separator: ", ")
    }

    private static func normalizeNewlines(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
    }

    private static func base64Lines(_ data: Data) -> String {
        data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
    }

    static func rfc2822Date(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f.string(from: date)
    }
}
