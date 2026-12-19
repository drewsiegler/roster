import GRDB

/// New values for one column of some records. Applying one gives back the change that undoes it.
public struct RecordChange: UndoableChange {
    let column: String
    /// By record ID. Only records the change makes a difference to.
    let values: [String: DatabaseValue]

    public var isEmpty: Bool { values.isEmpty }
    public var recordIDs: Set<String> { Set(values.keys) }

    public func applied(to database: AppDatabase) throws -> RecordChange { try RecordRepository(database).apply(self) }
}
