/// A column of a table, or a field in the detail column. Notes aren't here, because they only show in the detail column.
public enum RecordField: String, CaseIterable, Codable, Sendable {
    case name, sortName, pronouns, category, status, engagement, tags, email, phone, website, address
    case startsAt, endsAt, kind, createdAt, updatedAt, archivedAt
    case lastContact, followUpOn, followUpNote, touchedAt

    public enum Style: Sendable {
        case text, choice, date, dateTime, tags, readOnly
    }

    public func style(for kind: RecordKind) -> Style {
        switch self {
        case .name, .sortName, .pronouns, .category, .email, .phone, .website, .address, .followUpNote: .text
        case .followUpOn: .date
        case .status, .engagement: .choice
        case .tags: .tags
        case .startsAt, .endsAt: kind == .campaign ? .date : .dateTime
        case .kind, .createdAt, .updatedAt, .archivedAt, .lastContact, .touchedAt: .readOnly
        }
    }

    /// The fields that apply to a kind, in their default column order.
    public static func fields(for kind: RecordKind) -> [RecordField] {
        let own: [RecordField] = switch kind {
        case .person: [.name, .pronouns, .engagement, .lastContact, .followUpOn, .tags, .email, .phone, .website, .address, .sortName]
        case .org: [.name, .category, .engagement, .lastContact, .followUpOn, .tags, .email, .phone, .website, .address]
        case .campaign: [.name, .status, .startsAt, .endsAt, .tags, .website]
        case .event: [.name, .category, .startsAt, .endsAt, .address, .tags, .website]
        case .place: [.name, .category, .tags, .address, .website]
        case .issue: [.name, .tags, .website]
        }
        let shared: [RecordField] = own.contains(.followUpOn) ? [] : [.followUpOn, .lastContact]
        return own + shared + [.followUpNote, .createdAt, .updatedAt]
    }

    /// What a campaign's status can be.
    public static let statuses = ["active", "paused", "won", "lost"]

    /// Columns that start hidden.
    public static func hiddenAtFirst(for kind: RecordKind) -> Set<RecordField> {
        let own: Set<RecordField> = switch kind {
        case .person: [.website, .address, .sortName]
        case .org: [.address]
        case .campaign, .event, .place, .issue: [.website, .lastContact]
        }
        return own.union([.followUpNote, .createdAt, .updatedAt])
    }

    /// The `record` column that stores this field. Tags are stored in their own table, and contact is worked out from the log.
    var column: String? {
        switch self {
        case .tags, .lastContact, .touchedAt: nil
        case .engagement: "engagementRank"
        default: rawValue
        }
    }

    /// What its column is called. Drew's own columns can't use these names.
    public var title: String {
        switch self {
        case .name: "Name"
        case .sortName: "Sort Name"
        case .pronouns: "Pronouns"
        case .category: "Category"
        case .status: "Status"
        case .engagement: "Engagement"
        case .tags: "Tags"
        case .email: "Email"
        case .phone: "Phone"
        case .website: "Website"
        case .address: "Address"
        case .startsAt: "Starts"
        case .endsAt: "Ends"
        case .kind: "Kind"
        case .createdAt: "Added"
        case .updatedAt: "Changed"
        case .archivedAt: "Archived"
        case .lastContact: "Last Contact"
        case .followUpOn: "Follow-up"
        case .followUpNote: "Follow-up Note"
        case .touchedAt: "Touched"
        }
    }
}
