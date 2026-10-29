import Foundation

/// RFC 2047 encoded-words in mail headers.
public enum EncodedWords {
    public static func decode(_ header: String) -> String {
        guard header.contains("=?") else { return header }
        var result = ""
        var rest = Substring(header)
        var previousWasEncoded = false
        while let match = rest.firstMatch(of: /=\?([^?]+)\?([BbQq])\?([^?]*)\?=/) {
            let between = rest[rest.startIndex..<match.range.lowerBound]
            // Whitespace between two adjacent encoded words is ignored (RFC 2047 §6.2).
            if !(previousWasEncoded && between.allSatisfy(\.isWhitespace)) {
                result += between
            }
            if let decoded = decodeWord(charset: String(match.1), encoding: String(match.2), text: String(match.3)) {
                result += decoded
            } else {
                result += rest[match.range]
            }
            previousWasEncoded = true
            rest = rest[match.range.upperBound...]
        }
        result += rest
        return result
    }

    /// Space-separated encoded words, each within the 75-character limit (RFC 2047 §2), so the
    /// header can be folded between them.
    public static func encode(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { !$0.isASCII }) else { return text }
        return words(text).joined(separator: " ")
    }

    /// 39 bytes is 52 base64 characters, plus 12 for `=?UTF-8?B?` and `?=` makes 64: under the
    /// 75 limit with room for a ` filename="` prefix on a folded 78-character line.
    private static let maxBytesPerWord = 39

    private static func words(_ text: String) -> [String] {
        var chunks: [Data] = []
        var current = Data()
        // Whole scalars only: a word must not end inside a UTF-8 sequence.
        for scalar in text.unicodeScalars {
            let bytes = Data(String(scalar).utf8)
            if current.count + bytes.count > maxBytesPerWord {
                chunks.append(current)
                current = Data()
            }
            current.append(bytes)
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.map { "=?UTF-8?B?\($0.base64EncodedString())?=" }
    }

    private static func decodeWord(charset: String, encoding: String, text: String) -> String? {
        let data: Data?
        if encoding.uppercased() == "B" {
            data = Data(base64Encoded: text)
        } else {
            data = QuotedPrintable.decode(text.replacingOccurrences(of: "_", with: " "))
        }
        guard let data else { return nil }
        return Charset.string(from: data, charset: charset)
    }
}

enum QuotedPrintable {
    static func decode(_ text: String) -> Data {
        var out = Data()
        let bytes = Array(text.utf8)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "="), i + 2 < bytes.count {
                let hex = String(decoding: bytes[(i + 1)...(i + 2)], as: UTF8.self)
                if let value = UInt8(hex, radix: 16) {
                    out.append(value)
                    i += 3
                    continue
                }
            }
            out.append(b)
            i += 1
        }
        return out
    }
}

enum Charset {
    static func string(from data: Data, charset: String?) -> String {
        if let charset {
            let cf = CFStringConvertIANACharSetNameToEncoding(charset.trimmingCharacters(in: .whitespaces) as CFString)
            if cf != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
                if let s = String(data: data, encoding: encoding) { return s }
            }
        }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }
}
