/// What Set Stance was filled in with when Roster locked. It's kept just as it was typed, even half a date.
public struct StanceDraft: Codable, Hashable, Sendable {
    public var ids: [String]
    /// Nil if none was chosen yet.
    public var issueID: String?
    /// The name of a new issue, if it's about one.
    public var newIssue: String?
    public var level: StanceLevel?
    public var day: String
    public var note: String

    public init(ids: [String], issueID: String? = nil, newIssue: String? = nil, level: StanceLevel? = nil, day: String = "", note: String = "") {
        self.ids = ids
        self.issueID = issueID
        self.newIssue = newIssue
        self.level = level
        self.day = day
        self.note = note
    }
}
