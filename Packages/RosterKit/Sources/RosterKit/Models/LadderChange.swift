/// What adding or removing a level did to the numbers of the others.
public struct LadderChange: Equatable, Sendable {
    public var kind: RecordKind
    /// The new rank of each level that moved, by its old one.
    var ranks: [Int: Int] = [:]
    public internal(set) var removed: Int?
    /// Where the removed level's records went, as a new rank. Nil for no level.
    var replacement: Int?

    /// What a record's rank is now.
    public func rank(after old: Int?) -> Int? {
        guard let old else { return nil }
        return old == removed ? replacement : ranks[old] ?? old
    }

    /// The same filter with its level's new number, or nil if the level is gone.
    public func filter(after old: EngagementFilter) -> EngagementFilter? {
        if old.rank == removed { return nil }
        return switch old {
        case .atLeast(let rank): .atLeast(ranks[rank] ?? rank)
        case .opposedAtLeast(let rank): .opposedAtLeast(ranks[rank] ?? rank)
        }
    }
}

/// Finds records by their level.
public enum EngagementFilter: Hashable, Sendable {
    case atLeast(Int)
    /// For orgs. The rank is negative, and stronger opposition is further from zero.
    case opposedAtLeast(Int)

    public var rank: Int {
        switch self {
        case .atLeast(let rank), .opposedAtLeast(let rank): rank
        }
    }
}

/// A level and how many records are on it, archived ones included.
public struct LevelUse: Identifiable, Equatable, Sendable {
    public var level: EngagementLevel
    public var count: Int
    public var id: String { level.id }

    public init(level: EngagementLevel, count: Int) {
        self.level = level
        self.count = count
    }
}

public enum LadderError: Error, Equatable {
    case emptyName
    /// Another level of this kind is already called that.
    case nameTaken
    case full
    /// People and orgs always have at least one level of engagement.
    case lastLevel
    /// The level or the ladder doesn't exist, or it has changed since it was read.
    case gone
}
