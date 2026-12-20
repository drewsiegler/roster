/// Where everyone stands on an issue. Nobody from the Archive is in it, and everyone is in name order.
public struct Spectrum: Equatable, Sendable {
    /// Levels with nobody on them are left out.
    public var members: [StanceLevel: [RecordMatch]]
    /// People and orgs with a link to the issue, or to a campaign or event about it, but no stance yet.
    public var unknown: [RecordMatch]

    public init(members: [StanceLevel: [RecordMatch]] = [:], unknown: [RecordMatch] = []) {
        self.members = members
        self.unknown = unknown
    }
}
