/// One step of a ladder. Negative ranks are the orgs' adversarial ladder, and 0 is never used.
public struct EngagementLevel: Codable, Hashable, Identifiable, Sendable {
    public var kind: RecordKind
    public var rank: Int
    public var name: String

    public var id: String { "\(kind.rawValue) \(rank)" }
    public var isAdversarial: Bool { rank < 0 }

    public init(kind: RecordKind, rank: Int, name: String) {
        self.kind = kind
        self.rank = rank
        self.name = name
    }
}
