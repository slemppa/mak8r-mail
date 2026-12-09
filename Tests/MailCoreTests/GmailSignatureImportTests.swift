import Foundation
import Testing
@testable import MailCore

@Suite struct GmailSignatureImportTests {
    @Test func convertsHTMLAndSkipsEmptyAndDuplicates() {
        let remote = [
            SendAsSignature(email: "sami@mak8r.fi", html: "<div>Alex Example<br>Mak8r&nbsp;Oy</div>"),
            SendAsSignature(email: "alias@mak8r.fi", html: ""),
            SendAsSignature(email: "tyhja@mak8r.fi", html: "<div> </div>"),
        ]
        let first = GmailSignatureImport.newSignatures(from: remote, existing: [])
        #expect(first.map(\.name) == ["sami@mak8r.fi"])
        #expect(first.map(\.text) == ["Alex Example\nMak8r Oy"])
        #expect(GmailSignatureImport.newSignatures(from: remote, existing: first).isEmpty)
    }
}
