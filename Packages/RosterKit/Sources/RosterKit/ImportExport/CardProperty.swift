import Foundation

/// One line of a contact card, unfolded, like `item1.EMAIL;type=INTERNET;type=pref:jordan@example.org`.
struct CardProperty {
    /// In capitals, without the group in front.
    let name: String
    /// Names in capitals. A parameter with no name, as version 2.1 writes `TEL;HOME;VOICE:`, is a type, or the encoding.
    let parameters: [(name: String, value: String)]
    /// As written, after unfolding.
    private let raw: ArraySlice<UInt8>

    /// Nil if it isn't a line of a card.
    init?(_ line: [UInt8]) {
        var index = line.startIndex
        while index < line.endIndex, line[index] != Self.semicolon, line[index] != Self.colon { index += 1 }
        let fullName = String(decoding: line[..<index], as: UTF8.self)
        guard let last = fullName.split(separator: ".").last, index < line.endIndex else { return nil }
        name = last.uppercased()

        var parameters: [(name: String, value: String)] = []
        while index < line.endIndex, line[index] == Self.semicolon {
            index += 1
            let start = index
            var isQuoted = false
            while index < line.endIndex {
                let byte = line[index]
                if byte == Self.quote { isQuoted.toggle() } else if !isQuoted, byte == Self.semicolon || byte == Self.colon { break }
                index += 1
            }
            parameters.append(Self.parameter(String(decoding: line[start..<index], as: UTF8.self)))
        }
        guard index < line.endIndex, line[index] == Self.colon else { return nil }
        self.parameters = parameters
        raw = line[(index + 1)...]
    }

    private static func parameter(_ text: String) -> (name: String, value: String) {
        func unquoted(_ value: Substring) -> String {
            let value = value.trimmingCharacters(in: .whitespaces)
            return value.count > 1 && value.hasPrefix("\"") && value.hasSuffix("\"") ? String(value.dropFirst().dropLast()) : value
        }
        guard let equals = text.firstIndex(of: "=") else {
            let value = unquoted(text[...])
            return (encodings.contains(value.uppercased()) ? "ENCODING" : "TYPE", value)
        }
        return (text[..<equals].trimmingCharacters(in: .whitespaces).uppercased(), unquoted(text[text.index(after: equals)...]))
    }

    private static let encodings: Set<String> = ["QUOTED-PRINTABLE", "BASE64", "B", "8BIT", "7BIT"]
    private static let semicolon = UInt8(ascii: ";"), colon = UInt8(ascii: ":"), quote = UInt8(ascii: "\"")

    // MARK: Parameters

    private func values(of parameter: String) -> [String] { parameters.filter { $0.name == parameter }.map(\.value) }

    var isQuotedPrintable: Bool { values(of: "ENCODING").contains { $0.uppercased() == "QUOTED-PRINTABLE" } }

    /// Lower comes first: 1 for the preferred one, and 100 for one that says nothing.
    var preference: Int {
        if let number = values(of: "PREF").compactMap({ Int($0) }).min() { return number }
        let types = values(of: "TYPE").flatMap { $0.split(separator: ",") }.map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
        return types.contains("PREF") ? 1 : 100
    }

    // MARK: The value

    /// Decoded, with its escapes still in it, and every line break as `\n`.
    var text: String {
        let bytes = isQuotedPrintable ? Self.quotedPrintable(raw) : Array(raw)
        let text = String(validating: bytes, as: UTF8.self)
            ?? values(of: "CHARSET").first.flatMap(Self.encoding).flatMap { String(bytes: bytes, encoding: $0) }
            ?? String(bytes: bytes, encoding: .windowsCP1252)
            ?? String(decoding: bytes, as: UTF8.self)
        return text.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
    }

    /// The whole value, as one piece of text.
    var value: String { Self.unescaped(text[...]) }

    /// The parts between semicolons, as in a name or an address, with their escapes still in them.
    var rawComponents: [Substring] { Self.split(text[...], at: ";") }

    var components: [String] { rawComponents.map(Self.unescaped) }

    /// The items between commas, as in the categories.
    static func list(_ text: Substring) -> [String] { split(text, at: ",").map(unescaped) }

    private static func split(_ text: Substring, at separator: Character) -> [Substring] {
        var parts: [Substring] = [], start = text.startIndex, index = text.startIndex
        while index < text.endIndex {
            if text[index] == "\\" {
                index = text.index(after: index)
                if index < text.endIndex { index = text.index(after: index) }
                continue
            }
            if text[index] == separator {
                parts.append(text[start..<index])
                start = text.index(after: index)
            }
            index = text.index(after: index)
        }
        parts.append(text[start...])
        return parts
    }

    /// `\n`, `\,`, `\;`, `\:` and `\\`. A backslash before anything else stays, as in `C:\Users`.
    private static func unescaped(_ text: Substring) -> String {
        guard text.contains("\\") else { return String(text) }
        var result = "", index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            guard character == "\\", index < text.endIndex else {
                result.append(character)
                continue
            }
            switch text[index] {
            case "n", "N": result.append("\n")
            case ",", ";", ":", "\\": result.append(text[index])
            default: result.append("\\"); result.append(text[index])
            }
            index = text.index(after: index)
        }
        return result
    }

    private static func quotedPrintable(_ raw: ArraySlice<UInt8>) -> [UInt8] {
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

    private static func encoding(_ charset: String) -> String.Encoding? {
        let encoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
    }
}
