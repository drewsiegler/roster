import Foundation

/// Every record's name, ready to match against what's typed.
///
/// It's made when a search opens and dropped when it closes, so names aren't kept in memory for longer than that.
public struct NameIndex: Sendable {
    struct Entry: Sendable {
        var record: RecordMatch
        var name: SearchableName
        /// Lowercase.
        var email: [UInt16]?

        init(_ record: RecordMatch, email: String?) {
            self.record = record
            name = SearchableName(record.name)
            self.email = email.map { Array($0.lowercased().utf16) }
        }
    }

    /// Has no names in it.
    public static let empty = NameIndex([])

    private let entries: [Entry]

    /// - Parameter entries: In alphabetical order.
    init(_ entries: [Entry]) { self.entries = entries }

    /// The best matches first. Archived records come after all the others.
    public func matches(_ text: String, limit: Int) -> [RecordMatch] {
        let typed = SearchableName(text)
        let email = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf16)
        guard !email.isEmpty, limit > 0 else { return [] }

        var found = Array(repeating: [Int](), count: Rank.allCases.count * 2)
        for (index, entry) in entries.enumerated() {
            guard let rank = typed.rank(in: entry.name) ?? (entry.email?.starts(with: email) == true ? .email : nil) else { continue }
            let place = rank.rawValue + (entry.record.isArchived ? Rank.allCases.count : 0)
            if found[place].count < limit { found[place].append(index) }
        }
        return found.joined().prefix(limit).map { entries[$0].record }
    }

    /// How well a name matches, best first.
    enum Rank: Int, CaseIterable {
        case exact, start, words, initials, inside, inOrder, email
    }
}

/// A name without capitals, accents or punctuation, as UTF-16 so it's quick to compare.
struct SearchableName: Sendable {
    /// The words with one space between them.
    private let text: [UInt16]
    private let words: [Range<Int>]
    private static let space: UInt16 = 32

    init(_ name: String) {
        var folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // Letters like ł and ø aren't accented, so folding leaves them. Other scripts stay as they are.
        if !folded.utf8.allSatisfy({ $0 < 128 }) {
            folded = folded.applyingTransform(StringTransform("Latin-ASCII"), reverse: false)?.lowercased() ?? folded
        }
        var text: [UInt16] = []
        var words: [Range<Int>] = []
        var start: Int?
        for scalar in folded.unicodeScalars {
            let properties = scalar.properties
            if properties.isAlphabetic || properties.numericType != nil || properties.generalCategory == .nonspacingMark {
                if start == nil {
                    if !text.isEmpty { text.append(Self.space) }
                    start = text.count
                }
                text.append(contentsOf: UTF16.encode(scalar)!)
            } else if scalar != "'", scalar != "’", let first = start {
                // An apostrophe is inside a word, so "obrien" finds O’Brien.
                words.append(first..<text.count)
                start = nil
            }
        }
        if let start { words.append(start..<text.count) }
        self.text = text
        self.words = words
    }

    /// How well this matches a name when it's what Drew typed. Nil if it doesn't.
    func rank(in name: SearchableName) -> NameIndex.Rank? {
        guard !text.isEmpty else { return nil }
        if name.text.starts(with: text) { return name.text.count == text.count ? .exact : .start }
        if startsWords(of: name) { return .words }
        if words.count == 1, text.count >= 2, name.words.lazy.map({ name.text[$0.lowerBound] }).starts(with: text) { return .initials }
        if isInside(name.text) { return .inside }
        return isInOrder(in: name.text) ? .inOrder : nil
    }

    /// True if each word starts a different word of the name, in any order.
    private func startsWords(of name: SearchableName) -> Bool {
        guard words.count <= name.words.count else { return false }
        var left = name.words
        // Longest first: anything a longer word could take, a shorter start of it could take too.
        for word in words.count == 1 ? words : words.sorted(by: { $0.count > $1.count }) {
            guard let index = left.firstIndex(where: { name.text[$0].starts(with: text[word]) }) else { return false }
            left.remove(at: index)
        }
        return true
    }

    private func isInside(_ other: [UInt16]) -> Bool {
        guard text.count <= other.count else { return false }
        return (0...(other.count - text.count)).contains { other[$0] == text[0] && other[$0...].starts(with: text) }
    }

    /// True if the name has all the letters in this order, with others between them. Fewer than three would match nearly everything.
    private func isInOrder(in other: [UInt16]) -> Bool {
        var letters = text.lazy.filter { $0 != Self.space }.makeIterator()
        guard text.count(where: { $0 != Self.space }) >= 3, var next = letters.next() else { return false }
        for letter in other where letter == next {
            guard let following = letters.next() else { return true }
            next = following
        }
        return false
    }
}
