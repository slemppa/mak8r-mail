import Testing
@testable import MailCore

@Test func versionIsSet() {
    #expect(!MailCore.version.isEmpty)
}
