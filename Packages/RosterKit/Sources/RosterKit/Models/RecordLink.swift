/// A link as it reads from one of its records.
public struct RecordLink: Identifiable, Equatable, Sendable {
    public var id: String
    public var label: LinkLabel
    /// The record at the other end.
    public var other: RecordMatch
    public var details: LinkDetails

    /// - Parameter day: Like `2026-12-19`. A link is still current on the day it ends.
    public func isPast(on day: String) -> Bool {
        !details.isCurrent || details.endedOn.map { $0 < day } ?? false
    }
}

/// What Drew can say about a link. All of it is optional.
public struct LinkDetails: Hashable, Sendable {
    public var role: String?
    /// Days, like `2026-12-19`.
    public var startedOn: String?
    public var endedOn: String?
    public var note: String?
    /// False for a link that's over, whether or not it has an end date.
    public var isCurrent: Bool

    public init(role: String? = nil, startedOn: String? = nil, endedOn: String? = nil, note: String? = nil, isCurrent: Bool = true) {
        self.role = role
        self.startedOn = startedOn
        self.endedOn = endedOn
        self.note = note
        self.isCurrent = isCurrent
    }
}

/// What to link records to.
public enum LinkTarget: Hashable, Sendable {
    /// A record's ID.
    case record(String)
    /// A record that's made along with the link.
    case new(RecordKind, name: String)
}
