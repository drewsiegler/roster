import GRDB

/// What kind of contact an entry in the log was.
public enum InteractionType: String, CaseIterable, Codable, Sendable {
    case oneOnOne, call, text, email, meeting, event, canvass, note, other

    public var title: String {
        switch self {
        case .oneOnOne: "1:1"
        case .call: "Call"
        case .text: "Text"
        case .email: "Email"
        case .meeting: "Meeting"
        case .event: "Event"
        case .canvass: "Canvass"
        case .note: "Note"
        case .other: "Other"
        }
    }

    /// Writing a note about someone isn't talking to them.
    public var isContact: Bool { self != .note }
}

extension InteractionType: DatabaseValueConvertible {}

/// What an entry says.
public struct InteractionDetails: Codable, Hashable, Sendable {
    public var type: InteractionType
    /// UTC, like `2026-12-19T18:30:00.000Z`.
    public var occurredAt: String
    public var summary: String
    public var body: String

    public init(type: InteractionType = .oneOnOne, occurredAt: String, summary: String = "", body: String = "") {
        self.type = type
        self.occurredAt = occurredAt
        self.summary = summary
        self.body = body
    }
}

/// An entry in the log.
public struct Interaction: Identifiable, Hashable, Sendable {
    public var id: String
    public var details: InteractionDetails
    /// In name order.
    public var participants: [RecordMatch]
}
