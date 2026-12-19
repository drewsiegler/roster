/// What "Delete Forever" would take along with the records themselves.
public struct DeletionSummary: Equatable, Sendable {
    public struct Interaction: Equatable, Sendable {
        public var summary: String
        public var occurredAt: String
    }

    public var records = 0
    public var links = 0
    public var stances = 0
    public var customValues = 0
    public var wikiLinks = 0
    /// Interactions that no other record took part in.
    public var interactions: [Interaction] = []
}
