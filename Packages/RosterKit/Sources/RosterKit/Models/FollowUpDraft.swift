/// What Set Follow-up was filled in with when Roster locked. It's kept just as it was typed, even half a date.
public struct FollowUpDraft: Codable, Hashable, Sendable {
    public var ids: [String]
    public var day: String
    public var note: String

    public init(ids: [String], day: String = "", note: String = "") {
        self.ids = ids
        self.day = day
        self.note = note
    }
}
