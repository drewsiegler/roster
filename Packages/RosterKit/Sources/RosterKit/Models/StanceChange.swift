/// Stances that were added or deleted. Applying a change gives back the one that undoes it.
public struct StanceChange: UndoableChange {
    struct Entry: Equatable, Sendable {
        var id: String
        var recordID: String
        var issueID: String
        var level: StanceLevel
        var note: String?
        var recordedOn: String
        var createdAt: String
    }

    /// What applying this adds.
    var added: [Entry] = []
    /// What applying this deletes.
    var removed: [Entry] = []

    /// An issue that was made along with them.
    var issues = RowsChange()

    /// Changes nothing.
    public static let none = StanceChange()

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && issues.isEmpty }
    /// Whose stances they are.
    public var recordIDs: Set<String> { Set((added + removed).map(\.recordID)) }

    /// The issues they're on.
    public var issueIDs: Set<String> { Set((added + removed).map(\.issueID)) }

    public func applied(to database: AppDatabase) throws -> StanceChange { try StanceRepository(database).apply(self) }
}
