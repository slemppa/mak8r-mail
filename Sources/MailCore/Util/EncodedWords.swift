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

    public static func encode(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { !$0.isASCII }) else { return text }
        return "=?UTF-8?B?\(Data(text.utf8).base64EncodedString())?="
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
