public struct RecordSort: Codable, Hashable, Sendable {
    public var field: RecordField
    public var ascending: Bool

    public init(field: RecordField = .name, ascending: Bool = true) {
        self.field = field
        self.ascending = ascending
    }
}

/// Which records a table shows, and in what order.
public struct RecordQuery: Hashable, Sendable {
    public enum Scope: Sendable {
        case active, includingArchived, archivedOnly
    }

    /// Nil for every kind, as in the Archive and tag lists.
    public var kind: RecordKind?
    public var scope: Scope
    /// Every word has to match the start of a word in the record, its text custom fields, or an interaction it was part of.
    public var searchText: String
    public var tagID: String?
    /// Leaves out records with a lower level or none.
    public var minimumEngagement: Int?
    public var sort: RecordSort

    public init(
        kind: RecordKind? = nil, scope: Scope = .active, searchText: String = "", tagID: String? = nil,
        minimumEngagement: Int? = nil, sort: RecordSort = RecordSort()
    ) {
        self.kind = kind
        self.scope = scope
        self.searchText = searchText
        self.tagID = tagID
        self.minimumEngagement = minimumEngagement
        self.sort = sort
    }
}
