/// Tags put on records and taken off them.
public struct TagChange: UndoableChange {
    struct Use: Hashable, Sendable {
        var recordID: String
        var tagID: String
    }

    var creating: [Tag] = []
    /// Tags that go away if no record has them by the end.
    var deleting: [Tag] = []
    var adding: Set<Use> = []
    var removing: Set<Use> = []
    /// True for deleting a tag everywhere, which isn't a change to the records that had it.
    var isTidying = false

    public var isEmpty: Bool { creating.isEmpty && deleting.isEmpty && adding.isEmpty && removing.isEmpty }
    public var recordIDs: Set<String> { isTidying ? [] : Set(adding.union(removing).map(\.recordID)) }

    public func applied(to database: AppDatabase) throws -> TagChange { try TagRepository(database).apply(self) }
}

/// A new name for a tag.
public struct TagNameChange: UndoableChange {
    var tagID: String
    /// Nil if there's nothing to change.
    var name: String?

    /// Changes nothing.
    public static let none = TagNameChange(tagID: "")

    public var isEmpty: Bool { name == nil }
    public var recordIDs: Set<String> { [] }

    public func applied(to database: AppDatabase) throws -> TagNameChange {
        guard let name else { return self }
        return try TagRepository(database).rename(tagID, to: name)
    }
}
