/// One record as a table row: everything except its notes.
public struct RecordRow: Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: RecordKind
    public var name: String
    public var sortName: String?
    public var category: String?
    public var status: String?
    public var pronouns: String?
    public var email: String?
    public var phone: String?
    public var website: String?
    public var address: String?
    public var startsAt: String?
    public var endsAt: String?
    public var engagementRank: Int?
    /// A day, like `2026-12-19`.
    public var followUpOn: String?
    public var followUpNote: String?
    /// The latest entry they took part in, not counting notes. Lists leave it out unless they need it.
    public var lastContactAt: String?
    public var archivedAt: String?
    public var createdAt: String
    public var updatedAt: String
    /// In alphabetical order.
    public var tags: [Tag]
    /// Where they stand on the issue, in its Spectrum. Nil means Unknown there, and every other list leaves it out.
    public var stance: StanceLevel?

    /// When it was last changed or contacted, whichever is later.
    public var touchedAt: String { max(updatedAt, lastContactAt ?? "") }

    /// The stored text of a field, or nil if it's empty or isn't text.
    public subscript(field: RecordField) -> String? {
        switch field {
        case .name: name
        case .sortName: sortName
        case .pronouns: pronouns
        case .category: category
        case .status: status
        case .email: email
        case .phone: phone
        case .website: website
        case .address: address
        case .startsAt: startsAt
        case .endsAt: endsAt
        case .kind: kind.rawValue
        case .createdAt: createdAt
        case .updatedAt: updatedAt
        case .archivedAt: archivedAt
        case .followUpOn: followUpOn
        case .followUpNote: followUpNote
        case .lastContact: lastContactAt
        case .touchedAt: touchedAt
        case .engagement, .tags: nil
        }
    }
}

/// One record with everything the detail column shows.
@dynamicMemberLookup
public struct Record: Identifiable, Hashable, Sendable {
    public var row: RecordRow
    public var notes: String

    public var id: String { row.id }

    public subscript<Value>(dynamicMember keyPath: KeyPath<RecordRow, Value>) -> Value {
        row[keyPath: keyPath]
    }
}
