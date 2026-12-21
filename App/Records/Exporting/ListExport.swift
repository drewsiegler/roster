import Foundation
import RosterKit

/// The list that's showing, for File → Export List as CSV…: the columns that show, in their order, and the rows in
/// theirs. Values are written the way spreadsheets and Roster's own import read them: days as YYYY-MM-DD, times in the
/// Mac's time zone, choices and levels by name.
struct ListExport: Sendable {
    let columns: [ColumnID]
    let rows: [RecordRow]
    let levels: [RecordKind: [EngagementLevel]]
    let fields: [CustomField]
    let issues: [RecordMatch]
    var zone = TimeZone.current

    /// Settings can delete a column of Drew's, rename a level or change an issue while the sheet is open.
    func catchingUp(levels: [RecordKind: [EngagementLevel]], fields: [CustomField], issues: [RecordMatch]) -> ListExport {
        ListExport(columns: columns, rows: rows, levels: levels, fields: fields, issues: issues, zone: zone)
    }

    /// A column of Drew's or an issue can go away while the sheet is open. Its column is left out.
    private var kept: [ColumnID] { columns.filter { title($0) != nil } }

    private func title(_ column: ColumnID) -> String? {
        switch column {
        case .field(let field): field.title
        case .custom(let id): fields.first { $0.id == id }?.name
        case .stance(let issueID): issues.first { $0.id == issueID }?.stanceTitle
        }
    }

    /// Reads the values of Drew's columns and the stances fresh, because the list fills them in after its rows.
    @concurrent static func data(_ list: ListExport, fields: FieldRepository, stances: StanceRepository) async throws -> Data {
        let columns = list.kept
        let values = try fields.values(of: columns.compactMap(\.customID))
        var levels: [String: [String: StanceLevel]] = [:]
        for issueID in columns.compactMap(\.issueID) { levels[issueID] = try stances.current(on: issueID) }
        return list.csv(columns, values: values, stances: levels)
    }

    private func csv(_ columns: [ColumnID], values: [String: [String: String]], stances: [String: [String: StanceLevel]]) -> Data {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.timeZone = zone
        time.dateFormat = "yyyy-MM-dd HH:mm"
        let day = DateFormatter()
        day.locale = time.locale
        day.timeZone = zone
        day.dateFormat = "yyyy-MM-dd"
        let fieldsByID = Dictionary(fields.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lines = [columns.compactMap(title)]
        lines.reserveCapacity(rows.count + 1)
        for row in rows {
            lines.append(columns.map { column in
                switch column {
                case .field(let field): cell(row, field, time: time, day: day)
                case .custom(let id): fieldsByID[id].map { cell($0, values[id]?[row.id]) } ?? ""
                case .stance(let issueID): stances[issueID]?[row.id]?.title ?? ""
                }
            })
        }
        return DelimitedText.csv(lines)
    }

    private func cell(_ row: RecordRow, _ field: RecordField, time: DateFormatter, day: DateFormatter) -> String {
        switch field {
        case .engagement, .kind, .status:
            return row.display(field, levels: levels, zone: zone)
        case .tags:
            return row.tags.map(\.name).joined(separator: ", ")
        case .startsAt, .endsAt, .createdAt, .updatedAt, .archivedAt, .lastContact, .followUpOn, .touchedAt:
            guard let text = row[field] else { return "" }
            guard !Timestamp.isDay(text), let date = Timestamp.date(from: text) else { return text }
            // The day is what matters about contact, as in the list.
            return [.lastContact, .touchedAt].contains(field) ? day.string(from: date) : time.string(from: date)
        case .name, .sortName, .pronouns, .category, .email, .phone, .website, .address, .followUpNote:
            return row[field] ?? ""
        }
    }

    /// Numbers as they're stored, which every spreadsheet reads, and several choices with semicolons, as an import takes them.
    private func cell(_ field: CustomField, _ value: String?) -> String {
        guard let value else { return "" }
        switch field.type {
        case .text, .longText, .url, .number, .date: return value
        case .checkbox: return value == "1" ? "Yes" : ""
        case .choice, .multiChoice:
            let ids = Set(field.choiceIDs(in: value))
            return field.choices.filter { ids.contains($0.id) }.map(\.name).joined(separator: "; ")
        }
    }
}
