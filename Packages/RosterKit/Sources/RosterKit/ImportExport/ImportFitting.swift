import Foundation
import GRDB

/// Turns what a file says into what Roster stores. A value that doesn't fit its column goes in the notes instead, with
/// the column's name in front.
struct ImportFitting {
    enum Fit: Equatable {
        case store(String)
        /// It fits, and there's nothing to store, like an unticked checkbox.
        case nothing
        case unfitting
    }

    struct Fitted {
        /// `record` columns, besides the ones every record has.
        var columns: [String: DatabaseValue] = [:]
        /// By field ID.
        var values: [String: String] = [:]
        var notes = ""
        var unfitting = 0
    }

    /// By kind, then by how the name reads.
    private let levels: [RecordKind: [String: Int]]
    /// Drew's columns as they are now, in his order.
    private let fields: [CustomField]
    /// By `ImportPreview.NewColumn.key`, in the file's order.
    private let newFields: [(key: String, field: CustomField)]
    private let locale: Locale
    private let dates: ImportedDate

    init(_ db: Database, newFields: [(key: String, field: CustomField)], locale: Locale, dates: ImportedDate) throws {
        levels = Dictionary(grouping: try LadderRepository.fetchLevels(db), by: \.kind)
            .mapValues { Dictionary($0.map { ($0.name.readsAs, $0.rank) }) { first, _ in first } }
        fields = try FieldRepository.fetchFields(db)
        self.newFields = newFields
        self.locale = locale
        self.dates = dates
    }

    func fit(_ record: ImportedRecord) -> Fitted {
        var fitted = Fitted(), lines: [String] = []
        for field in RecordField.allCases {
            guard let text = record.values[.field(field)] else { continue }
            if let value = fit(text, field, record.kind), let column = field.column { fitted.columns[column] = value } else { lines.append("\(field.title): \(text)") }
        }
        let columns = fields.filter { $0.kind == record.kind }.map { (record.values[.custom($0.id)], $0) }
            + newFields.map { (record.newValues[$0.key], $0.field) }
        for case let (text?, field) in columns {
            switch fit(text, field) {
            case .store(let value): fitted.values[field.id] = value
            case .nothing: break
            case .unfitting: lines.append("\(field.name): \(text)")
            }
        }
        // A column that was deleted after Drew matched it.
        for case (.custom(let id), let text) in record.values.sorted(by: { $0.value < $1.value }) where !fields.contains(where: { $0.id == id }) { lines.append(text) }
        fitted.unfitting = lines.count
        let notes = (record.notes + [lines.joined(separator: "\n")]).filter { !$0.isEmpty }.joined(separator: "\n\n")
        if record.extraContacts.isEmpty {
            fitted.notes = notes
        } else {
            var info = OtherContactInfo(notes: notes)
            info.add(lines: record.extraContacts.compactMap { contact in
                guard let line = RecordRepository.cleaned(contact.value).map({ OtherContactInfo.Line(field: contact.field, value: $0) }) else { return nil }
                let own = record.values[.field(contact.field)].map { OtherContactInfo.Line(field: contact.field, value: $0) }
                return own?.isSame(as: line) == true ? nil : line
            })
            fitted.notes = info.notes
        }
        return fitted
    }

    /// Nil if it doesn't fit.
    private func fit(_ text: String, _ field: RecordField, _ kind: RecordKind) -> DatabaseValue? {
        guard RecordField.fields(for: kind).contains(field) else { return nil }
        switch field.style(for: kind) {
        case .text: return RecordRepository.cleaned(text)?.databaseValue
        case .date: return dates.day(from: text)?.databaseValue
        case .dateTime: return dates.moment(from: text)?.databaseValue
        case .choice where field == .status: return RecordField.statuses.first { $0.readsAs == text.readsAs }?.databaseValue
        case .choice: return levels[kind]?[text.readsAs]?.databaseValue
        case .tags, .readOnly: return nil
        }
    }

    func fit(_ text: String, _ field: CustomField) -> Fit {
        func stored(_ value: String?) -> Fit { value.map(Fit.store) ?? .unfitting }
        switch field.type {
        case .text, .url: return stored(RecordRepository.cleaned(text))
        case .longText: return .store(text)
        case .number: return stored(RecordRepository.cleaned(text).flatMap { TypedNumber.stored($0, locale: locale) })
        case .date: return stored(dates.day(from: text))
        case .checkbox:
            if text == "1" { return .store("1") }
            if text == "0" { return .nothing }
            return ImportGuess.checkboxWords[text.lowercased()].map { $0 ? .store("1") : .nothing } ?? .unfitting
        case .choice, .multiChoice:
            let names = field.type == .choice ? [text] : ImportGuess.choiceNames(in: text)
            let ids = names.compactMap { name in field.choices.first { $0.name.readsAs == name.readsAs }?.id }
            guard ids.count == names.count else { return .unfitting }
            return stored(field.value(choosing: ids))
        }
    }
}
