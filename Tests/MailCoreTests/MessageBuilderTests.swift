import Foundation
import Testing
@testable import MailCore

@Suite struct MessageBuilderTests {
    let me = MailAddress(name: "Sami", email: "sami.kiias@gmail.com")

    func message(subject: String = "Hei", body: String = "Moi!\nToinen rivi", attachments: [OutgoingAttachment] = []) -> OutgoingMessage {
        OutgoingMessage(
            from: me,
            to: [MailAddress(name: "Matti", email: "matti@example.fi")],
            cc: [MailAddress(name: nil, email: "pekka@example.fi")],
            bcc: [MailAddress(name: nil, email: "salainen@example.fi")],
            subject: subject,
            body: body,
            inReplyTo: "<m1@example.fi>",
            references: "<m0@example.fi> <m1@example.fi>",
            attachments: attachments,
            date: Date(timeIntervalSince1970: 1_758_612_000)
        )
    }

    func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

    func headerBlock(_ raw: String) -> String {
        String(raw[..<raw.range(of: "\r\n\r\n")!.lowerBound])
    }

    @Test func writesHeaders() {
        let raw = text(MessageBuilder.build(message()))
        let headers = headerBlock(raw)
        #expect(headers.contains("From: \"Sami\" <sami.kiias@gmail.com>"))
        #expect(headers.contains("To: \"Matti\" <matti@example.fi>"))
        #expect(headers.contains("Cc: pekka@example.fi"))
        #expect(headers.contains("Bcc: salainen@example.fi"))
        #expect(headers.contains("Subject: Hei"))
        #expect(headers.contains("MIME-Version: 1.0"))
        #expect(headers.contains("In-Reply-To: <m1@example.fi>"))
        #expect(headers.contains("References: <m0@example.fi> <m1@example.fi>"))
        #expect(headers.contains("Date: "))
        #expect(headers.contains("Message-ID: <"))
    }

    @Test func encodesNonASCIISubject() {
        let raw = text(MessageBuilder.build(message(subject: "Hyvää päivää")))
        let subjectLine = headerBlock(raw).split(separator: "\r\n").first { $0.hasPrefix("Subject: ") }!
        #expect(subjectLine.hasPrefix("Subject: =?UTF-8?B?"))
        #expect(EncodedWords.decode(String(subjectLine.dropFirst(9))) == "Hyvää päivää")
    }

    @Test func longHeadersAreFolded() {
        var m = message(subject: String(repeating: "Hyvää päivää ", count: 20),
                        attachments: [OutgoingAttachment(filename: String(repeating: "pöytäkirja ", count: 12) + ".pdf", mimeType: "application/pdf", data: Data([1]))])
        m.references = (1...20).map { "<message-\($0)@mail.example.fi>" }.joined(separator: " ")
        let raw = text(MessageBuilder.build(m, boundary: "B"))
        #expect(raw.components(separatedBy: "\r\n").filter { $0.utf8.count > 78 } == [])
        let unfolded = raw.replacingOccurrences(of: "\r\n ", with: " ")
        let subject = unfolded.components(separatedBy: "\r\n").first { $0.hasPrefix("Subject: ") }!
        #expect(EncodedWords.decode(String(subject.dropFirst(9))) == m.subject)
        #expect(unfolded.contains("References: \(m.references!)\r\n"))
        let disposition = unfolded.components(separatedBy: "\r\n").first { $0.hasPrefix("Content-Disposition: ") }!
        #expect(EncodedWords.decode(String(disposition.split(separator: "\"")[1])) == m.attachments[0].filename)
    }

    @Test func singlePartBodyIsBase64UTF8() throws {
        let raw = text(MessageBuilder.build(message(body: "Hei äiti\nterveisiä")))
        #expect(raw.contains("Content-Type: text/plain; charset=utf-8"))
        #expect(raw.contains("Content-Transfer-Encoding: base64"))
        let body = String(raw[raw.range(of: "\r\n\r\n")!.upperBound...]).replacingOccurrences(of: "\r\n", with: "")
        let decoded = try #require(Data(base64Encoded: body))
        #expect(String(decoding: decoded, as: UTF8.self) == "Hei äiti\r\nterveisiä")
    }

    @Test func omitsReplyHeadersWhenAbsent() {
        var m = message()
        m.inReplyTo = nil
        m.references = nil
        let headers = headerBlock(text(MessageBuilder.build(m)))
        #expect(!headers.contains("In-Reply-To"))
        #expect(!headers.contains("References"))
    }

    @Test func multipartWithAttachment() {
        let payload = Data((0..<200).map { UInt8($0) })
        let raw = text(MessageBuilder.build(
            message(attachments: [OutgoingAttachment(filename: "raportti.pdf", mimeType: "application/pdf", data: payload)]),
            boundary: "BOUNDARY"
        ))
        #expect(raw.contains("Content-Type: multipart/mixed; boundary=\"BOUNDARY\""))
        #expect(raw.contains("--BOUNDARY\r\nContent-Type: text/plain; charset=utf-8"))
        #expect(raw.contains("Content-Type: application/pdf; name=\"raportti.pdf\""))
        #expect(raw.contains("Content-Disposition: attachment; filename=\"raportti.pdf\""))
        #expect(raw.hasSuffix("--BOUNDARY--\r\n"))
        let lines = raw.components(separatedBy: "\r\n")
        #expect(lines.allSatisfy { $0.count <= 998 })
        let attachmentBody = raw.components(separatedBy: "Content-Transfer-Encoding: base64\r\n\r\n").last!
            .components(separatedBy: "\r\n--BOUNDARY--")[0]
        #expect(attachmentBody.components(separatedBy: "\r\n").allSatisfy { $0.count <= 76 })
        #expect(Data(base64Encoded: attachmentBody.replacingOccurrences(of: "\r\n", with: "")) == payload)
    }

    @Test func nonASCIIFilenameIsEncoded() {
        let raw = text(MessageBuilder.build(
            message(attachments: [OutgoingAttachment(filename: "kuva äiti.jpg", mimeType: "image/jpeg", data: Data([1]))]),
            boundary: "B"
        ))
        #expect(raw.contains("filename=\"=?UTF-8?B?"))
    }

    @Test func usesCRLFOnly() {
        let raw = text(MessageBuilder.build(message()))
        #expect(!raw.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }

    @Test func headerValuesCannotInjectNewHeaders() {
        var m = message(subject: "Re: Hi\r\nBcc: x@evil.com")
        m.to = [MailAddress(name: "Evil\r\nBcc: y@evil.com", email: "a@b.fi")]
        m.references = "<a@b>\r\nBcc: z@evil.com"
        m.attachments = [OutgoingAttachment(filename: "x\r\nBcc: w@evil.com.pdf", mimeType: "application/pdf", data: Data([1]))]
        let raw = text(MessageBuilder.build(m, boundary: "B"))
        let lines = raw.components(separatedBy: "\r\n")
        #expect(lines.filter { $0.hasPrefix("Bcc:") } == ["Bcc: salainen@example.fi"])
    }
}
