/// Anything that can be a table column: one of Roster's fields, one of Drew's, or a stance on an issue.
public enum ColumnID: Hashable, Sendable {
    case field(RecordField)
    /// - Parameter: A `CustomField`'s ID.
    case custom(String)
    /// - Parameter: An issue's record ID.
    case stance(String)
}

/// Saved as one string. Layouts from before Drew could add columns have only Roster's fields, by name.
extension ColumnID: RawRepresentable, Codable {
    private static let custom = "field:", stance = "stance:"

    public init?(rawValue: String) {
        func id(after prefix: String) -> String? {
            rawValue.hasPrefix(prefix) && rawValue.count > prefix.count ? String(rawValue.dropFirst(prefix.count)) : nil
        }
        if let id = id(after: Self.custom) {
            self = .custom(id)
        } else if let id = id(after: Self.stance) {
            self = .stance(id)
        } else if let field = RecordField(rawValue: rawValue) {
            self = .field(field)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .field(let field): field.rawValue
        case .custom(let id): Self.custom + id
        case .stance(let id): Self.stance + id
        }
    }

    /// Nil unless it's one of Roster's own.
    public var field: RecordField? { if case .field(let field) = self { field } else { nil } }
    /// Nil unless it's one of Drew's.
    public var customID: String? { if case .custom(let id) = self { id } else { nil } }
    /// Nil unless it's a stance.
    public var issueID: String? { if case .stance(let id) = self { id } else { nil } }
}
