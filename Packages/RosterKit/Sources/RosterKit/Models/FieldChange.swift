/// New values for one of Drew's columns. Applying one gives back the change that undoes it.
public struct FieldChange: UndoableChange {
    let fieldID: String
    /// By record ID. Nil clears it. Only records the change makes a difference to.
    let values: [String: String?]

    /// Changes nothing.
    public static let none = FieldChange(fieldID: "", values: [:])

    public var isEmpty: Bool { values.isEmpty }
    public var recordIDs: Set<String> { Set(values.keys) }

    public func applied(to database: AppDatabase) throws -> FieldChange { try FieldRepository(database).apply(self) }
}
