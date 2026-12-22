import Foundation

/// Contact cards to hand to other people or apps, in vCard 3.0, which works best with Contacts and phones.
enum CardWriter {
    /// All that a card can have. Nothing else Roster knows about someone can reach the file.
    struct Person: Equatable, Sendable {
        var name: String
        var sortName: String?
        var email: String?
        var phone: String?
        var website: String?
        var address: String?
        /// Where they work now, or else what they're a member of.
        var org: String?
        var role: String?
        var notes = ""
    }

    static func file(_ people: [Person], includingNotes: Bool) -> Data {
        var data = Data()
        for person in people {
            for line in card(person, includingNotes: includingNotes) { append(line, to: &data) }
        }
        return data
    }

    private static func card(_ person: Person, includingNotes: Bool) -> [String] {
        let name = nameParts(person)
        var lines = ["BEGIN:VCARD", "VERSION:3.0", "N:\(escaped(name.family));\(escaped(name.given));;;\(escaped(name.suffix))", "FN:\(escaped(person.name))"]
        func add(_ property: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            lines.append("\(property):\(value)")
        }
        add("ORG", person.org.map(escaped))
        add("TITLE", person.role.map(escaped))
        add("EMAIL;TYPE=INTERNET", person.email.map(escaped))
        add("TEL", person.phone.map(escaped))
        add("URL", person.website.map(link))
        // Box, extended, street, city, region, postal code, country. Roster keeps an address as one piece, so it's all in the street.
        add("ADR", person.address.map { ";;\(escaped($0));;;;" })
        if includingNotes { add("NOTE", escaped(person.notes)) }
        return lines + ["END:VCARD"]
    }

    /// Contacts and phones show a name from its parts, so together they're always the whole name.
    ///
    /// The sort name says where the family name is, if it's this name in another order. If not, it's the last word that
    /// reads like a name, and what Drew typed as the sort name stays out of the card.
    private static func nameParts(_ person: Person) -> (family: String, given: String, suffix: String) {
        let words = words(person.name[...])
        let family = familyName(in: words, sortName: person.sortName)
        func joined(_ words: ArraySlice<String>) -> String { words.joined(separator: " ") }
        guard let family else { return ("", joined(words[...]), "") }
        let before = words[..<family.lowerBound], after = words[family.upperBound...]
        // The family name can come first.
        return before.isEmpty ? (joined(words[family]), joined(after), "") : (joined(words[family]), joined(before), joined(after))
    }

    private static func familyName(in words: [String], sortName: String?) -> Range<Int>? {
        if let sortName, let comma = sortName.firstIndex(of: ",") {
            let family = Self.words(sortName[..<comma]), given = Self.words(sortName[sortName.index(after: comma)...])
            if !family.isEmpty, !given.isEmpty, family.count < words.count, Set(given).isSubset(of: words) {
                let starts = (0...(words.count - family.count)).reversed()
                if let start = starts.first(where: { Array(words[$0..<($0 + family.count)]) == family }) { return start..<(start + family.count) }
            }
        }
        guard let last = words.lastIndex(where: { $0.contains(where: \.isLetter) && !suffixes.contains($0) }), last > 0 else { return nil }
        return last..<(last + 1)
    }

    private static let suffixes: Set<String> = ["Jr.", "Jr", "Sr.", "Sr", "II", "III", "IV"]

    private static func words(_ text: Substring) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// A line break in a value can never start a line of the file.
    private static func escaped(_ text: String) -> String {
        var result = ""
        for character in text {
            switch character {
            case "\\", ",", ";": result += "\\\(character)"
            case _ where character.isNewline: result += "\\n"
            default: result.append(character)
            }
        }
        return result
    }

    /// A comma in a web address is part of it, and some apps would keep a backslash in front. Contacts needs one before a
    /// semicolon, or it drops the rest.
    private static func link(_ text: String) -> String {
        String(text.filter { !$0.isNewline }).replacing("\\", with: "\\\\").replacing(";", with: "\\;")
    }

    /// Ends the line the way the format asks, and folds it at 75 bytes, never inside a character's bytes.
    private static func append(_ line: String, to data: inout Data) {
        var length = 0
        for scalar in line.unicodeScalars {
            let bytes = UTF8.encode(scalar) ?? UTF8.encodedReplacementCharacter
            if length + bytes.count > 75 {
                data.append(contentsOf: [0x0D, 0x0A, 0x20])
                length = 1
            }
            data.append(contentsOf: bytes)
            length += bytes.count
        }
        data.append(contentsOf: [0x0D, 0x0A])
    }
}
