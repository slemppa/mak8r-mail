import Foundation
import Testing
@testable import MailCore

@Suite struct Base64URLTests {
    @Test func decodesWithoutPadding() {
        #expect(Base64URL.decode("SGk").map { String(decoding: $0, as: UTF8.self) } == "Hi")
    }

    @Test func roundtripsURLSafeAlphabet() {
        let data = Data([0xFB, 0xFF, 0xBF, 0x00, 0x3E])
        let encoded = Base64URL.encode(data)
        #expect(!encoded.contains("+") && !encoded.contains("/") && !encoded.contains("="))
        #expect(Base64URL.decode(encoded) == data)
    }

    @Test func rejectsGarbage() {
        #expect(Base64URL.decode("@@@") == nil)
    }
}

@Suite struct EncodedWordsTests {
    @Test func decodesUTF8Base64() {
        #expect(EncodedWords.decode("=?UTF-8?B?w6TDpGtrw7ZzZXQ=?=") == "ääkköset")
    }

    @Test func decodesLatin1QuotedPrintable() {
        #expect(EncodedWords.decode("=?ISO-8859-1?Q?Hyv=E4=E4_p=E4iv=E4=E4?=") == "Hyvää päivää")
    }

    @Test func joinsAdjacentEncodedWords() {
        let header = "=?UTF-8?Q?Tervehdys_?= =?UTF-8?Q?yst=C3=A4v=C3=A4?= ja muut"
        #expect(EncodedWords.decode(header) == "Tervehdys ystävä ja muut")
    }

    @Test func plainTextPassesThrough() {
        #expect(EncodedWords.decode("Hello world") == "Hello world")
    }

    @Test func encodeLeavesASCIIUnchanged() {
        #expect(EncodedWords.encode("Hei") == "Hei")
    }

    @Test func encodeSplitsLongTextIntoShortWords() {
        let text = String(repeating: "Hyvää päivää äiti, ", count: 10) + "😀👍🏽"
        let encoded = EncodedWords.encode(text)
        let words = encoded.split(separator: " ")
        #expect(words.count > 1)
        #expect(words.allSatisfy { $0.count <= 75 && $0.hasPrefix("=?UTF-8?B?") && $0.hasSuffix("?=") })
        // Each word decodes on its own, so none ends inside a UTF-8 sequence.
        #expect(words.allSatisfy { !EncodedWords.decode(String($0)).hasPrefix("=?") })
        #expect(words.map { EncodedWords.decode(String($0)) }.joined() == text)
        #expect(EncodedWords.decode(encoded) == text)
    }

    @Test func encodeRoundtripsNonASCII() {
        let encoded = EncodedWords.encode("Hyvä päivä")
        #expect(encoded.hasPrefix("=?UTF-8?B?"))
        #expect(EncodedWords.decode(encoded) == "Hyvä päivä")
    }
}

@Suite struct HTMLTextTests {
    @Test func stripsTagsAndDecodesEntities() {
        let text = HTMLText.plainText(fromHTML: "<p>Hei&nbsp;<b>Alex</b></p><br>Moi &amp; kiitos &#228;")
        #expect(text.contains("Hei Alex"))
        #expect(text.contains("Moi & kiitos ä"))
        #expect(!text.contains("<"))
    }

    @Test func dropsStyleAndScript() {
        let text = HTMLText.plainText(fromHTML: "<style>p{color:red}</style><script>alert(1)</script><div>Sisältö</div>")
        #expect(text == "Sisältö")
    }

    @Test func blockElementsBecomeLineBreaks() {
        let text = HTMLText.plainText(fromHTML: "<div>Rivi 1</div><div>Rivi 2</div>")
        #expect(text == "Rivi 1\nRivi 2")
    }

    @Test func escapesSpecialCharacters() {
        #expect(HTMLText.escape("<a href=\"x\">&'") == "&lt;a href=&quot;x&quot;&gt;&amp;&#39;")
    }
}
