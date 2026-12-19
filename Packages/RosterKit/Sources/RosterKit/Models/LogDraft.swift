/// Someone or something in an entry.
public enum Participant: Codable, Hashable, Sendable {
    /// A record's ID.
    case record(String)
    /// A record that's made along with the entry.
    case new(RecordKind, name: String)
}

/// What Quick Log has been filled in with. It's saved as an entry, or kept as it is when Roster locks first.
public struct LogDraft: Codable, Hashable, Sendable {
    /// The entry it changes. Nil for a new one.
    public var editing: String?
    public var details: InteractionDetails
    public var participants: [Participant]
    public var followUp: FollowUp?
    /// Which participants get the follow-up.
    public var followUpFor: Set<Participant>
    /// Links the people in it to the events in it.
    public var addsAttendees: Bool

    public init(
        editing: String? = nil, details: InteractionDetails, participants: [Participant] = [], followUp: FollowUp? = nil,
        followUpFor: Set<Participant> = [], addsAttendees: Bool = false
    ) {
        self.editing = editing
        self.details = details
        self.participants = participants
        self.followUp = followUp
        self.followUpFor = followUpFor
        self.addsAttendees = addsAttendees
    }
}
