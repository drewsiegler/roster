/// What "Delete Forever" would take along with the records themselves.
public struct DeletionSummary: Equatable, Sendable {
    public struct Interaction: Equatable, Sendable {
        public var summary: String
        public var occurredAt: String

        public init(summary: String, occurredAt: String) {
            self.summary = summary
            self.occurredAt = occurredAt
        }
    }

    public var records = 0
    public var links = 0
    public var stances = 0
    public var customValues = 0
    public var wikiLinks = 0
    /// Interactions that no other record took part in.
    public var interactions: [Interaction] = []

    public init(
        records: Int = 0, links: Int = 0, stances: Int = 0, customValues: Int = 0, wikiLinks: Int = 0, interactions: [Interaction] = []
    ) {
        self.records = records
        self.links = links
        self.stances = stances
        self.customValues = customValues
        self.wikiLinks = wikiLinks
        self.interactions = interactions
    }
}
