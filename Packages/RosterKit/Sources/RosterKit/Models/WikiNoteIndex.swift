import Foundation

/// The vault's notes, ready to match against what's typed.
///
/// It's made when the Link Note sheet opens and dropped when it closes, so names aren't kept in memory for longer than that.
public struct WikiNoteIndex: Sendable {
    private struct Entry: Sendable {
        let note: WikiNote
        let title: SearchableName
        /// Its folder and its title.
        let path: SearchableName
    }

    /// Has no notes in it.
    public static let empty = WikiNoteIndex([])

    private let entries: [Entry]

    public init(_ notes: [WikiNote]) {
        entries = notes.sortedByTitle().map {
            Entry(note: $0, title: SearchableName($0.title), path: SearchableName([$0.folder, $0.title].compactMap(\.self).joined(separator: " ")))
        }
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// The best matches first, and notes that only match with their folder last. All of them, by title, if nothing is typed.
    public func matches(_ text: String, limit: Int = 50) -> [WikiNote] {
        guard !text.allSatisfy(\.isWhitespace) else { return entries.prefix(limit).map(\.note) }
        let typed = SearchableName(text), ranks = NameIndex.Rank.allCases.count
        var found = Array(repeating: [Int](), count: ranks * 2)
        for (index, entry) in entries.enumerated() {
            guard let place = typed.rank(in: entry.title)?.rawValue ?? typed.rank(in: entry.path).map({ $0.rawValue + ranks }) else { continue }
            if found[place].count < limit { found[place].append(index) }
        }
        return found.joined().prefix(limit).map { entries[$0].note }
    }
}

extension Sequence<WikiNote> {
    /// As Finder sorts names, and by folder when two are the same.
    func sortedByTitle() -> [WikiNote] {
        map { (note: $0, title: $0.title) }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.note.relativePath < $1.note.relativePath : order == .orderedAscending
        }.map(\.note)
    }
}
