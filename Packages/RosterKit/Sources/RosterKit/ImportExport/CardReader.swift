/// Splits a file of contact cards into cards, and each card into its lines, unfolded. A card that never ends is left
/// out and counted, and the next one is read as usual.
struct CardReader {
    struct Result {
        var cards: [[CardProperty]] = []
        var damaged = 0
        /// False if the file has no cards at all, so it's something else.
        var sawCard = false
    }

    private enum Line {
        case none
        case building(isQuotedPrintable: Bool)
        /// A photo or anything else Roster doesn't read, which can be megabytes. It ends at the next field.
        case skipping
    }

    private static let skipped: Set<String> = ["PHOTO", "LOGO", "SOUND", "KEY"]
    private static let cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n"), space = UInt8(ascii: " "), tab = UInt8(ascii: "\t")
    private static let semicolon = UInt8(ascii: ";"), colon = UInt8(ascii: ":"), dot = UInt8(ascii: "."), equals = UInt8(ascii: "=")

    private var result = Result()
    private var card: [CardProperty]?
    private var line = Line.none
    private var pending: [UInt8] = []

    /// - Parameter bytes: UTF-8, or another 8-bit encoding.
    static func read(_ bytes: UnsafeBufferPointer<UInt8>) -> Result {
        var reader = CardReader()
        var start = 0, index = 0
        while index < bytes.count {
            let byte = bytes[index]
            guard byte == cr || byte == lf else {
                index += 1
                continue
            }
            reader.take(UnsafeBufferPointer(rebasing: bytes[start..<index]))
            index += byte == cr && index + 1 < bytes.count && bytes[index + 1] == lf ? 2 : 1
            start = index
        }
        reader.take(UnsafeBufferPointer(rebasing: bytes[start..<bytes.count]))
        reader.endLine()
        if reader.card != nil { reader.result.damaged += 1 }
        return reader.result
    }

    private mutating func take(_ text: UnsafeBufferPointer<UInt8>) {
        // In quoted-printable, an equals sign at the end means the next line goes on, and a space there is only a space.
        if case .building(true) = line, pending.last == Self.equals {
            pending.removeLast()
            pending.append(contentsOf: text)
            return
        }
        // Otherwise a line that starts with a space or a tab goes on from the one before.
        if let first = text.first, first == Self.space || first == Self.tab {
            if case .building = line { pending.append(contentsOf: text.dropFirst()) }
            return
        }
        // Blank lines come between cards, and after an old-style photo.
        if text.allSatisfy({ $0 == Self.space || $0 == Self.tab }) { return }
        if let name = Self.propertyName(text) {
            endLine()
            if Self.skipped.contains(name) {
                line = .skipping
            } else {
                pending.append(contentsOf: text)
                line = .building(isQuotedPrintable: Self.isQuotedPrintable(text))
            }
            return
        }
        // Not a field: some apps write the lines of a note as they are.
        if case .building = line {
            pending.append(Self.lf)
            pending.append(contentsOf: text)
        }
    }

    private mutating func endLine() {
        defer {
            pending.removeAll(keepingCapacity: true)
            line = .none
        }
        guard case .building = line, let property = CardProperty(pending) else { return }
        let isCard = property.name == "BEGIN" || property.name == "END" ? property.value.trimmingCharacters(in: .whitespaces).uppercased() == "VCARD" : false
        switch property.name {
        case "BEGIN" where isCard:
            result.sawCard = true
            if card != nil { result.damaged += 1 }
            card = []
        case "END" where isCard:
            if let card { result.cards.append(card) }
            card = nil
        default:
            card?.append(property)
        }
    }

    /// In capitals, without the group, if the line starts like a field: `item1.EMAIL;` or `FN:`.
    private static func propertyName(_ text: UnsafeBufferPointer<UInt8>) -> String? {
        var nameStart = 0, length = 0, sawDot = false
        for (index, byte) in text.enumerated() {
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                UInt8(ascii: "-"), UInt8(ascii: "_"):
                length += 1
            case dot where !sawDot && length > 0:
                sawDot = true
                nameStart = index + 1
                length = 0
            case semicolon, colon:
                guard length > 0 else { return nil }
                return String(decoding: UnsafeBufferPointer(rebasing: text[nameStart..<index]), as: UTF8.self).uppercased()
            default:
                return nil
            }
        }
        return nil
    }

    private static func isQuotedPrintable(_ text: UnsafeBufferPointer<UInt8>) -> Bool {
        let end = text.firstIndex(of: colon) ?? text.count
        return String(decoding: UnsafeBufferPointer(rebasing: text[0..<end]), as: UTF8.self).uppercased().contains("QUOTED-PRINTABLE")
    }
}
