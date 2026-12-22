/// An entry logged, edited or deleted, along with the follow-ups and links that went with it.
public struct LogChange: UndoableChange {
    /// A row of the `interaction` table, and who was there.
    struct Entry: Hashable, Sendable {
        var id: String
        var details: InteractionDetails
        var createdAt: String
        /// Record IDs.
        var participants: Set<String>
    }

    struct Step: Hashable, Sendable {
        /// Nil if it isn't there.
        var from: Entry?
        var to: Entry?
    }

    public static let none = LogChange()

    /// The people and other records that were made along with it.
    var records = RowsChange()
    var steps: [Step] = []
    var followUps = FollowUpChange()
    var links = LinkChange()

    public var isEmpty: Bool { records.isEmpty && steps.isEmpty && followUps.isEmpty && links.isEmpty }
    public var recordIDs: Set<String> {
        steps.reduce(records.recordIDs.union(followUps.recordIDs).union(links.recordIDs)) { $0.union($1.from?.participants ?? []).union($1.to?.participants ?? []) }
    }

    public func applied(to database: AppDatabase) throws -> LogChange { try InteractionRepository(database).apply(self) }
}
