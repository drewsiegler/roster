/// Where someone stands on an issue, from one end of the spectrum of allies to the other.
public enum StanceLevel: Int, CaseIterable, Codable, Comparable, Sendable {
    case activeOpponent = -2, opponent, neutral, ally, activeAlly

    public static func < (a: StanceLevel, b: StanceLevel) -> Bool { a.rawValue < b.rawValue }
}

/// One line of someone's history on an issue. Changing a stance adds another one.
public struct Stance: Identifiable, Equatable, Sendable {
    public var id: String
    /// A person or an org.
    public var recordID: String
    public var issue: RecordMatch
    public var level: StanceLevel
    public var note: String?
    /// A day, like `2026-12-19`.
    public var recordedOn: String
    public var createdAt: String
}

public enum StanceError: Error, Equatable {
    /// It would count as where someone stands before they do.
    case inTheFuture
    case invalidDate
    /// Only people and orgs have stances, and only on issues.
    case wrongKind
    /// The issue isn't there any more.
    case gone
    /// A new issue needs a name.
    case emptyName
    /// An issue that would be new is in the Archive already.
    case inTheArchive
}

/// Leaves out records by where they stand on one issue now.
public struct StanceFilter: Hashable, Sendable {
    public var issueID: String
    public var levels: Set<StanceLevel>
    /// Keeps the ones without a stance on it.
    public var includesUnknown: Bool

    public init(issueID: String, levels: Set<StanceLevel>, includesUnknown: Bool = false) {
        self.issueID = issueID
        self.levels = levels
        self.includesUnknown = includesUnknown
    }
}
