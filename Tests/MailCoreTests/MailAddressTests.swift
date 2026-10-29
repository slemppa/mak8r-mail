import Testing
@testable import MailCore

@Suite struct MailAddressTests {
    @Test func parsesListWithQuotedComma() {
        let list = AddressParser.parseList("\"Meikäläinen, Matti\" <matti@x.fi>, b@y.com, Liisa <l@z.fi>")
        #expect(list == [
            MailAddress(name: "Meikäläinen, Matti", email: "matti@x.fi"),
            MailAddress(name: nil, email: "b@y.com"),
            MailAddress(name: "Liisa", email: "l@z.fi"),
        ])
    }

    @Test func decodesEncodedDisplayName() {
        let list = AddressParser.parseList("=?UTF-8?B?w4RpdGk=?= <aiti@x.fi>")
        #expect(list.first?.name == "Äiti")
    }

    @Test func emptyInputGivesEmptyList() {
        #expect(AddressParser.parseList("  ").isEmpty)
    }

    @Test func displayNameFallsBackToEmail() {
        #expect(MailAddress(name: nil, email: "a@b.fi").displayName == "a@b.fi")
        #expect(MailAddress(name: "Matti", email: "a@b.fi").displayName == "Matti")
    }

    @Test func rfc5322QuotesAndEncodesName() {
        #expect(MailAddress(name: "Matti M.", email: "a@b.fi").rfc5322 == "\"Matti M.\" <a@b.fi>")
        #expect(MailAddress(name: nil, email: "a@b.fi").rfc5322 == "a@b.fi")
        #expect(MailAddress(name: "Äiti", email: "a@b.fi").rfc5322.hasPrefix("=?UTF-8?B?"))
    }

    @Test func formattedIsUnencodedAndQuotesOnlyWhenNeeded() {
        #expect(MailAddress(name: "Matti Mäkinen", email: "m@x.fi").formatted == "Matti Mäkinen <m@x.fi>")
        #expect(MailAddress(name: "Mäkinen, Matti", email: "m@x.fi").formatted == "\"Mäkinen, Matti\" <m@x.fi>")
        #expect(MailAddress(name: "Matti \"M\" M.", email: "m@x.fi").formatted == "\"Matti \\\"M\\\" M.\" <m@x.fi>")
        #expect(MailAddress(name: nil, email: "m@x.fi").formatted == "m@x.fi")
        for address in [MailAddress(name: "Mäkinen, Matti", email: "m@x.fi"), MailAddress(name: "Matti \"M\" M.", email: "m@x.fi"), MailAddress(name: "Äiti", email: "a@b.fi")] {
            #expect(AddressParser.parseList(address.formatted) == [address])
        }
    }

    @Test func validityCheck() {
        #expect(MailAddress(name: nil, email: "a@b.fi").isValid)
        #expect(!MailAddress(name: nil, email: "foo").isValid)
    }
}
