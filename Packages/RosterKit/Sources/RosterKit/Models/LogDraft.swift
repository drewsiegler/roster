/// Someone or something in an entry.
public enum Participant: Codable, Hashable, Sendable {
    /// A record's ID.
    case record(String)
    /// A record that's made along with the entry, with an email if it's known.
    case new(RecordKind, name: String, email: String? = nil)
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
    /// A name that was typed, with nobody chosen for it yet.
    public var unfinishedName: String
    /// True if it's about a follow-up that was just marked done.
    public var isAboutFollowUp: Bool
    /// What the email it was filled in from left for Drew to decide. Nil if it wasn't an email.
    public var email: EmailQuestions?

    public init(
        editing: String? = nil, details: InteractionDetails, participants: [Participant] = [], followUp: FollowUp? = nil,
        followUpFor: Set<Participant> = [], addsAttendees: Bool = false, unfinishedName: String = "", isAboutFollowUp: Bool = false,
        email: EmailQuestions? = nil
    ) {
        self.editing = editing
        self.details = details
        self.participants = participants
        self.followUp = followUp
        self.followUpFor = followUpFor
        self.addsAttendees = addsAttendees
        self.unfinishedName = unfinishedName
        self.isAboutFollowUp = isAboutFollowUp
        self.email = email
    }
}
