import Foundation
import Testing
@testable import MailCore

@Suite struct MessageParserTests {
    @Test func multipartMessageHasBodiesAndAttachment() throws {
        let thread = MessageParser.thread(try Fixture.thread("thread_full_multipart"))
        #expect(thread.messages.count == 2)
        let m = thread.messages[1]
        #expect(m.textBody == "Liitteenä agenda.\n\nLiisa")
        #expect(m.htmlBody?.contains("<b>agenda</b>") == true)
        #expect(m.attachments.count == 1)
        let a = try #require(m.attachments.first)
        #expect(a.filename == "agenda.pdf")
        #expect(a.mimeType == "application/pdf")
        #expect(a.attachmentID == "att1")
        #expect(a.messageID == "m2")
        #expect(a.size == 12345)
    }

    @Test func inlineImagePartKeepsContentID() throws {
        let json = #"{"id":"t","messages":[{"id":"m","threadId":"t","payload":{"mimeType":"multipart/related","parts":[{"partId":"0","mimeType":"text/html","body":{"data":"PGltZyBzcmM9ImNpZDpsb2dvQHgiPg"}},{"partId":"1","mimeType":"image/png","headers":[{"name":"Content-ID","value":"<logo@x>"}],"body":{"attachmentId":"att9","size":10}}]}}]}"#
        let m = MessageParser.thread(try JSONDecoder().decode(GmailThreadDTO.self, from: Data(json.utf8))).messages[0]
        #expect(m.htmlBody == "<img src=\"cid:logo@x\">")
        let a = try #require(m.attachments.first)
        #expect(a.contentID == "logo@x")
        #expect(a.attachmentID == "att9")
    }

    @Test func appleMailHTMLAroundImageIsJoined() throws {
        func b64(_ s: String) -> String {
            Data(s.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        // alternative[ text, mixed[ html, image, html ], html ]: one body per alternative, the mixed pieces joined.
        let json = #"{"id":"t","messages":[{"id":"m","threadId":"t","payload":{"mimeType":"multipart/alternative","parts":[{"mimeType":"text/plain","body":{"data":"\#(b64("Alku\nLoppu"))"}},{"mimeType":"multipart/mixed","parts":[{"mimeType":"text/html","body":{"data":"\#(b64("<p>Alku</p>"))"}},{"partId":"1.1","mimeType":"image/jpeg","filename":"kuva.jpg","body":{"attachmentId":"att1","size":10}},{"mimeType":"text/html","body":{"data":"\#(b64("<p>Loppu</p>"))"}}]},{"mimeType":"text/html","body":{"data":"\#(b64("<p>Toinen</p>"))"}}]}}]}"#
        let m = MessageParser.thread(try JSONDecoder().decode(GmailThreadDTO.self, from: Data(json.utf8))).messages[0]
        #expect(m.htmlBody == "<p>Alku</p><p>Loppu</p>")
        #expect(m.textBody == "Alku\nLoppu")
        #expect(m.attachments.map(\.filename) == ["kuva.jpg"])
    }

    @Test func headersAreParsed() throws {
        let thread = MessageParser.thread(try Fixture.thread("thread_full_multipart"))
        let first = thread.messages[0]
        #expect(first.subject == "Tapaaminen torstaina")
        #expect(first.from == MailAddress(name: "Matti Meikäläinen", email: "matti@example.fi"))
        #expect(first.messageIDHeader == "<m1@example.fi>")
        #expect(first.date == Date(timeIntervalSince1970: 1_758_612_000))
        let second = thread.messages[1]
        #expect(second.to.map(\.email) == ["sami.kiias@gmail.com", "matti@example.fi"])
        #expect(second.cc == [MailAddress(name: "Pekka", email: "pekka@example.fi")])
        #expect(second.replyTo.map(\.email) == ["liisa.work@example.fi"])
        #expect(second.references == "<m1@example.fi>")
        #expect(second.isUnread)
        #expect(thread.subject == "Tapaaminen torstaina")
        #expect(thread.labelIDs.isSuperset(of: ["INBOX", "UNREAD", "STARRED"]))
    }

    @Test func latin1BodyDecodes() throws {
        let m = MessageParser.thread(try Fixture.thread("thread_full_latin1")).messages[0]
        #expect(m.textBody == "Hyvää päivää, tässä uutiset.")
        #expect(m.subject == "Päivän uutiset")
    }

    @Test func htmlOnlyMessage() throws {
        let m = MessageParser.thread(try Fixture.thread("thread_full_html_only")).messages[0]
        #expect(m.textBody == nil)
        #expect(m.htmlBody?.contains("Viikon <b>tarjoukset</b>") == true)
        #expect(m.plainTextForQuoting == "Viikon tarjoukset\nKahvi 3 €")
    }

    @Test func summaryFromMetadata() throws {
        let s = MessageParser.summary(try Fixture.thread("thread_metadata"), me: "sami.kiias@gmail.com")
        #expect(s.id == "t1")
        #expect(s.subject == "Tapaaminen")
        #expect(s.isUnread)
        #expect(s.isStarred)
        #expect(s.hasAttachments)
        #expect(s.messageCount == 2)
        #expect(s.snippet == "It's liitteenä")
        #expect(s.date == Date(timeIntervalSince1970: 1_758_612_120))
        // Latest message is from me, so the row shows the other participant.
        #expect(s.sender == "Matti Meikäläinen")
    }

    @Test func summaryOnlyFromMeShowsMina() throws {
        var dto = try Fixture.thread("thread_metadata")
        dto.messages?.removeFirst()
        let s = MessageParser.summary(dto, me: "sami.kiias@gmail.com")
        #expect(s.sender == "Minä")
    }
}
