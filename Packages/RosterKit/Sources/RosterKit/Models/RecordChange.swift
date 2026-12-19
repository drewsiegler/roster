import GRDB

/// New values for one column of some records. Applying one gives back the change that undoes it.
public struct RecordChange: Equatable, Sendable {
    let column: String
    /// By record ID. Only records the change makes a difference to.
    let values: [String: DatabaseValue]

    public var isEmpty: Bool { values.isEmpty }
    public var recordIDs: Set<String> { Set(values.keys) }
}
