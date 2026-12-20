/// Leaves out records by what's in one of Drew's columns.
public enum FieldFilter: Hashable, Sendable {
    /// Records with at least one of these choices.
    case isAny(String, of: Set<String>)
    case isBlank(String)
    case isNotBlank(String)

    public var fieldID: String {
        switch self {
        case .isAny(let id, _), .isBlank(let id), .isNotBlank(let id): id
        }
    }

    /// The same filter for the columns there are now.
    ///
    /// - Returns: Nil if its column is gone, or every choice it looks for.
    public func fitted(to fields: [CustomField]) -> FieldFilter? {
        guard let field = fields.first(where: { $0.id == fieldID }) else { return nil }
        guard case .isAny(let id, let choices) = self else { return self }
        let left = choices.intersection(field.choices.map(\.id))
        return left.isEmpty ? nil : .isAny(id, of: left)
    }
}
