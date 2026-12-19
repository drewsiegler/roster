import Foundation

public struct Tag: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var color: String?

    public init(id: String, name: String, color: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
    }

    /// The names in text like "housing, mutual aid". A comma always separates names, so no name can have one in it.
    /// Names that differ only in capitals are the same, and the first one counts.
    public static func names(in text: String) -> [String] {
        var names: [String] = []
        for part in text.split(separator: ",") {
            let name = part.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !name.isEmpty, !names.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) { names.append(name) }
        }
        return names
    }
}
