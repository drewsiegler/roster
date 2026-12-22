import Foundation

/// The ways that contact cards and emails write text with more than plain letters in it.
enum EncodedText {
    /// Each `=C3` is a byte. An equals sign before anything else stays.
    static func quotedPrintable(_ raw: ArraySlice<UInt8>) -> [UInt8] {
        func hex(_ byte: UInt8) -> UInt8? {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
            case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
            case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
            default: nil
            }
        }
        var bytes: [UInt8] = [], index = raw.startIndex
        bytes.reserveCapacity(raw.count)
        while index < raw.endIndex {
            let byte = raw[index]
            if byte == UInt8(ascii: "="), index + 2 < raw.endIndex, let high = hex(raw[index + 1]), let low = hex(raw[index + 2]) {
                bytes.append(high << 4 | low)
                index += 3
            } else {
                bytes.append(byte)
                index += 1
            }
        }
        return bytes
    }

    /// The encoding with a name like `iso-8859-1`.
    static func encoding(_ charset: String) -> String.Encoding? {
        let encoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
    }

    /// Text with pieces like `=?UTF-8?Q?Caf=C3=A9?=` in it, as in an email's subject and names. A piece that can't be
    /// decoded stays as it is.
    static func decodingWords(in text: String) -> String {
        var result = "", rest = text[...]
        /// The bytes so far of the pieces that are next to each other. A letter can be split between two of them.
        var open: (charset: String, bytes: [UInt8], raw: String)?
        func finish() {
            guard let word = open else { return }
            open = nil
            let isUTF8 = word.charset.lowercased() == "utf-8"
            result += isUTF8 ? String(decoding: word.bytes, as: UTF8.self)
                : encoding(word.charset).flatMap { String(bytes: word.bytes, encoding: $0) } ?? word.raw
        }
        while let match = rest.firstMatch(of: /=\?([^?*\s]+)(?:\*[^?\s]*)?\?([BbQq])\?([^?]*)\?=/) {
            let before = rest[..<match.range.lowerBound], charset = String(match.1)
            rest = rest[match.range.upperBound...]
            guard let bytes = bytes(match.3, isBase64: match.2.lowercased() == "b"), encoding(charset) != nil else {
                finish()
                result += before + match.0
                continue
            }
            // The space between two pieces only keeps them apart.
            let isNext = open != nil && before.allSatisfy(\.isWhitespace)
            if isNext, open?.charset.lowercased() == charset.lowercased() {
                open?.bytes += bytes
                open?.raw += before + match.0
            } else {
                finish()
                if !isNext { result += before }
                open = (charset, bytes, String(match.0))
            }
        }
        finish()
        return result + rest
    }

    private static func bytes(_ text: Substring, isBase64: Bool) -> [UInt8]? {
        guard isBase64 else {
            let underscore = UInt8(ascii: "_"), space = UInt8(ascii: " ")
            return quotedPrintable(text.utf8.map { $0 == underscore ? space : $0 }[...])
        }
        let bare = text.prefix { $0 != "=" }
        return Data(base64Encoded: bare + String(repeating: "=", count: (4 - bare.count % 4) % 4)).map(Array.init)
    }
}
