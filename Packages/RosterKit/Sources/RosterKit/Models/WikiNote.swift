import Foundation

/// A note in Drew's Obsidian vault. Roster knows its name and folder, and never what it says.
public struct WikiNote: Hashable, Sendable {
    /// From the vault's folder, like "People/Jordan Example.md".
    public let relativePath: String

    /// - Parameter relativePath: As the drive has it. An accent can be written as one character or two, and Swift takes both
    ///   for the same text, so they're the same note.
    public init(_ relativePath: String) { self.relativePath = relativePath }

    /// The file's name without ".md", as Obsidian shows it.
    public var title: String {
        String((relativePath.split(separator: "/").last ?? "").dropLast(Self.ending.count))
    }

    /// Nil at the top of the vault.
    public var folder: String? {
        relativePath.lastIndex(of: "/").map { String(relativePath[..<$0]) }
    }

    /// Opens the note in Obsidian. Everything but plain letters and digits is encoded, because a bare & or # would cut
    /// the name short.
    public func url(inVault name: String) -> URL? {
        func encoded(_ text: String) -> String? {
            text.precomposedStringWithCanonicalMapping.addingPercentEncoding(withAllowedCharacters: Self.plain)
        }
        guard let vault = encoded(name), let file = encoded(relativePath) else { return nil }
        return URL(string: "obsidian://open?vault=\(vault)&file=\(file)")
    }

    static let ending = ".md"
    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

/// A note that a record is linked to.
public struct LinkedNote: Identifiable, Hashable, Sendable {
    public let id: String
    /// The vault's name when it was linked.
    public let vaultName: String
    public let note: WikiNote
}
