import Foundation
import RosterKit

extension RecordField {
    /// What the Edit menu says after "Undo".
    var changeName: String {
        switch self {
        case .followUpOn, .followUpNote: "Follow-up"
        default: "\(title) Change"
        }
    }

    /// A table column's width before Drew changes it.
    var columnWidth: Double {
        switch self {
        case .name: 200
        case .email, .website, .address, .tags, .followUpNote: 180
        case .startsAt, .endsAt, .createdAt, .updatedAt, .archivedAt: 170
        case .sortName, .category, .engagement: 140
        case .phone, .lastContact, .followUpOn, .touchedAt: 120
        case .pronouns, .status, .kind: 90
        }
    }
}

extension RecordRow {
    /// A field the way a table shows it. Blank if it's empty.
    func display(
        _ field: RecordField, levels: [RecordKind: [EngagementLevel]], locale: Locale = .current, zone: TimeZone = .current
    ) -> String {
        switch field {
        case .engagement:
            return levels[kind]?.first { $0.rank == engagementRank }?.name ?? ""
        case .tags:
            return tags.map(\.name).formatted(.list(type: .and, width: .narrow).locale(locale))
        case .kind:
            return kind.singular
        case .status:
            return status?.capitalized ?? ""
        case .startsAt, .endsAt, .createdAt, .updatedAt, .archivedAt, .lastContact, .followUpOn, .touchedAt:
            guard let text = self[field] else { return "" }
            if Timestamp.isDay(text) {
                let style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: zone)
                return Timestamp.date(fromDay: text, in: zone)?.formatted(style) ?? text
            }
            // The day is what matters about contact.
            let hasTime = ![.lastContact, .touchedAt].contains(field)
            let style = Date.FormatStyle(date: .abbreviated, time: hasTime ? .shortened : .omitted, locale: locale, timeZone: zone)
            return Timestamp.date(from: text)?.formatted(style) ?? text
        case .name, .sortName, .pronouns, .category, .email, .phone, .website, .address, .followUpNote:
            return self[field] ?? ""
        }
    }
}
