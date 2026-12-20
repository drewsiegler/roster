public struct RecordSort: Codable, Hashable, Sendable {
    public var column: ColumnID
    public var ascending: Bool

    public init(column: ColumnID, ascending: Bool = true) {
        self.column = column
        self.ascending = ascending
    }

    public init(field: RecordField = .name, ascending: Bool = true) {
        self.init(column: .field(field), ascending: ascending)
    }

    /// `field` is from before Drew could add columns.
    private enum CodingKeys: String, CodingKey { case column = "field", ascending }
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
    /// Leaves out records with no level.
    public var engagement: EngagementFilter?
    /// Every one has to fit.
    public var fieldFilters: [FieldFilter]
    /// Every one has to fit.
    public var stanceFilters: [StanceFilter]
    /// One of the lists that Roster keeps by itself.
    public var smartList: SmartList?
    /// Leaves out records without a follow-up from before this day.
    public var overdueOn: String?
    /// Fills in when each record was last contacted. It takes reading the whole log, so only lists that show it ask.
    public var needsLastContact: Bool
    public var sort: RecordSort

    public init(
        kind: RecordKind? = nil, scope: Scope = .active, searchText: String = "", tagID: String? = nil,
        engagement: EngagementFilter? = nil, fieldFilters: [FieldFilter] = [],
        stanceFilters: [StanceFilter] = [], smartList: SmartList? = nil, overdueOn: String? = nil,
        needsLastContact: Bool = false,
        sort: RecordSort = RecordSort()
    ) {
        self.kind = kind
        self.scope = scope
        self.searchText = searchText
        self.tagID = tagID
        self.engagement = engagement
        self.fieldFilters = fieldFilters
        self.stanceFilters = stanceFilters
        self.smartList = smartList
        self.overdueOn = overdueOn
        self.needsLastContact = needsLastContact
        self.sort = sort
    }

    /// True if the log has to be read.
    var readsLog: Bool {
        if needsLastContact || [.field(.lastContact), .field(.touchedAt)].contains(sort.column) { return true }
        return switch smartList {
        case .goingCold, .recent: true
        case .followUps, .spectrum, nil: false
        }
    }

    /// True if Drew's columns decide which records show or in what order.
    var readsFields: Bool { !fieldFilters.isEmpty || sort.column.customID != nil }

    /// True if stances do.
    var readsStances: Bool { !issueIDs.isEmpty }

    /// The issues whose stances have to be worked out.
    var issueIDs: Set<String> { Set(stanceFilters.map(\.issueID) + [sort.column.issueID, smartList?.issueID].compactMap(\.self)) }
}
