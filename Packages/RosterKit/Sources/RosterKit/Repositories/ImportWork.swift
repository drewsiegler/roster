import Foundation
import GRDB

/// The preview and the writing for one import.
struct ImportWork {
    let locale: Locale
    let dates: ImportedDate

    // MARK: The preview

    /// - Parameter check: Called for every row. Throw from it to stop.
    func preview(
        _ records: [ImportedRecord], newColumns: [ImportPreview.NewColumn], check: () throws -> Void, _ db: Database
    ) throws -> ImportPreview {
        var preview = ImportPreview()
        preview.newColumns = try Self.named(Self.withChoices(newColumns, from: records), db)
        let fitting = try ImportFitting(db, newFields: preview.newColumns.map { ($0.key, Self.field($0)) }, locale: locale, dates: dates)
        let kept = records.enumerated().filter { RecordRepository.cleaned($0.element.name) != nil }
        preview.skipped = records.count - kept.count

        var lookalikes = try ImportLookalikes(Set(kept.map(\.element.kind)), file: kept.map(\.element), db)
        let rows = try kept.map { index, record in
            try check()
            return ImportPreview.Row(id: index, record: record, looksLike: lookalikes.next(record), isSkipped: false, unfitting: fitting.fit(record).unfitting)
        }
        preview.rows = rows.filter { $0.looksLike != nil } + rows.filter { $0.looksLike == nil }

        let names = kept.flatMap { $0.element.links.map { ImportPreview.LinkedName(kind: $0.kind, name: $0.name) } }
        let existing = try Self.existing(Set(names.map(\.kind)), db)
        for name in Set(names) {
            guard let ids = existing[name], ids.count > 1 else { continue }
            let matches = try Self.matches(ids, db)
            preview.ambiguous[name] = ids.compactMap { matches[$0] }
        }
        return preview
    }

    /// The choices in the file, for a choice column. One with none is text instead.
    private static func withChoices(_ columns: [ImportPreview.NewColumn], from records: [ImportedRecord]) -> [ImportPreview.NewColumn] {
        columns.map { column in
            guard column.type.hasChoices else { return column }
            var column = column
            for record in records {
                guard let text = record.newValues[column.key] else { continue }
                for name in column.type == .choice ? [text] : ImportGuess.choiceNames(in: text) {
                    guard let name = RecordRepository.cleaned(name), !column.choices.contains(where: { $0.readsAs == name.readsAs }) else { continue }
                    column.choices.append(name)
                }
            }
            if column.choices.isEmpty { column.type = .text }
            return column
        }
    }

    /// Names that no other column of the kind has, nor any of Roster's own: "Email" would be "Email 2".
    private static func named(_ columns: [ImportPreview.NewColumn], _ db: Database) throws -> [ImportPreview.NewColumn] {
        var taken = try FieldRepository.fetchFields(db).map { ($0.kind, $0.name.readsAs) }
        return columns.map { column in
            let own = (RecordField.fields(for: column.kind).map(\.title) + ["Notes"]).map(\.readsAs)
            func isTaken(_ name: String) -> Bool { own.contains(name.readsAs) || taken.contains { $0 == (column.kind, name.readsAs) } }
            var column = column, number = 2
            let base = column.name
            while isTaken(column.name) {
                column.name = "\(base) \(number)"
                number += 1
            }
            taken.append((column.kind, column.name.readsAs))
            return column
        }
    }

    private static func field(_ column: ImportPreview.NewColumn, id: String = UUID().uuidString) -> CustomField {
        CustomField(id: id, kind: column.kind, name: column.name, type: column.type, choices: column.choices.map { .init(name: $0) })
    }

    /// Records in Roster that a linked-record column could mean, by name, oldest first. The Archive is left out.
    private static func existing(_ kinds: Set<RecordKind>, _ db: Database) throws -> [ImportPreview.LinkedName: [String]] {
        var existing: [ImportPreview.LinkedName: [String]] = [:]
        for kind in kinds {
            let rows = try Row.fetchCursor(db, sql: "SELECT id, name FROM record WHERE kind = ? AND archivedAt IS NULL ORDER BY rowid", arguments: [kind])
            while let row = try rows.next() { existing[.init(kind: kind, name: row[1]), default: []].append(row[0]) }
        }
        return existing
    }

    private static func matches(_ ids: [String], _ db: Database) throws -> [String: RecordMatch] {
        let sql = "SELECT \(RecordMatch.columns(of: "record")) FROM record WHERE id IN (SELECT value FROM json_each(?))"
        return Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: sql, arguments: [RecordRepository.json(ids)]).map {
            let match = RecordMatch(row: $0)
            return (match.id, match)
        })
    }

    // MARK: Writing

    func run(_ preview: ImportPreview, tag: String?, at timestamp: String, progress: (Double) throws -> Void, _ db: Database) throws -> RowsChange {
        var undo = RowsChange()
        var newFields: [(key: String, field: CustomField)] = []
        for column in preview.newColumns {
            let field = Self.field(column)
            try db.execute(
                sql: """
                    INSERT INTO fieldDefinition (id, kind, name, type, options, sortOrder)
                    SELECT ?, ?, ?, ?, ?, ifnull(max(sortOrder), 0) + 1 FROM fieldDefinition
                    """,
                arguments: [field.id, field.kind, field.name, field.type.rawValue, try FieldRepository.options(field)])
            undo.removing.insert(.init(.fieldDefinition, field.id))
            newFields.append((column.key, field))
        }
        let fitting = try ImportFitting(db, newFields: newFields, locale: locale, dates: dates)
        let rows = preview.rows.filter { !$0.isSkipped }.sorted { $0.id < $1.id }
        let existing = try Self.existing(Set(rows.flatMap { $0.record.links.map(\.kind) }), db)
        var tagIDs: [String: String] = [:], linked: [ImportPreview.LinkedName: String] = [:]

        func tagID(_ name: String) throws -> String {
            if let id = tagIDs[name.lowercased()] { return id }
            let sql = "SELECT id FROM tag WHERE name = ? COLLATE \(DatabaseCollation.localizedCaseInsensitiveCompare.name)"
            let id = try String.fetchOne(db, sql: sql, arguments: [name]) ?? {
                let id = UUID().uuidString
                try db.execute(sql: "INSERT INTO tag (id, name) VALUES (?, ?)", arguments: [id, name])
                undo.removing.insert(.init(.tag, id))
                return id
            }()
            tagIDs[name.lowercased()] = id
            return id
        }

        /// The one Drew chose, or the oldest one with the name, or a new one.
        func recordID(for link: ImportedRecord.Link) throws -> String {
            let name = ImportPreview.LinkedName(kind: link.kind, name: link.name)
            if let id = linked[name] { return id }
            let ids = existing[name] ?? []
            let id = try preview.chosen[name].flatMap { ids.contains($0) ? $0 : nil } ?? ids.first ?? {
                let id = try RecordRepository.insert(link.kind, name: RecordRepository.cleaned(link.name) ?? link.name, at: timestamp, db)
                undo.removing.insert(.init(.record, id))
                return id
            }()
            linked[name] = id
            return id
        }

        // A linked name that's also a row of the file, like a company's own card, links to that row, unless Roster has
        // one already. So the records all go in first, then the links.
        let ids = rows.map { _ in UUID().uuidString }
        for (row, id) in zip(rows, ids) {
            let name = ImportPreview.LinkedName(kind: row.record.kind, name: RecordRepository.cleaned(row.record.name) ?? row.record.name)
            if existing[name] == nil, linked[name] == nil { linked[name] = id }
        }

        let step = max(1, rows.count / 100)
        for (offset, (row, id)) in zip(rows, ids).enumerated() {
            if offset.isMultiple(of: step) { try progress(0.9 * Double(offset) / Double(rows.count)) }
            let record = row.record, fitted = fitting.fit(record)
            var values = fitted.columns
            values["id"] = id.databaseValue
            values["kind"] = record.kind.databaseValue
            values["name"] = (RecordRepository.cleaned(record.name) ?? record.name).databaseValue
            values["notes"] = fitted.notes.databaseValue
            values["createdAt"] = timestamp.databaseValue
            values["updatedAt"] = timestamp.databaseValue
            try Self.insert(values, into: "record", db)
            undo.removing.insert(.init(.record, id))

            for (fieldID, value) in fitted.values {
                try Self.insert(["recordId": id.databaseValue, "fieldId": fieldID.databaseValue, "value": value.databaseValue], into: "fieldValue", db)
                undo.removing.insert(.init(.fieldValue, id, fieldID))
            }
            for name in Tag.names(in: (record.tags + [tag].compactMap(\.self)).joined(separator: ",")) {
                let tagID = try tagID(name)
                try Self.insert(["recordId": id.databaseValue, "tagId": tagID.databaseValue], into: "recordTag", db)
                undo.removing.insert(.init(.recordTag, id, tagID))
            }
        }
        for (offset, (row, id)) in zip(rows, ids).enumerated() {
            if offset.isMultiple(of: step) { try progress(0.9 + 0.1 * Double(offset) / Double(rows.count)) }
            var done: Set<String> = []
            for link in row.record.links {
                let other = try recordID(for: link)
                let (from, to) = link.label.isForward ? (id, other) : (other, id)
                guard other != id, done.insert("\(other) \(link.label.typeID) \(link.label.isForward)").inserted else { continue }
                let linkID = UUID().uuidString
                try Self.insert([
                    "id": linkID.databaseValue, "fromId": from.databaseValue, "typeId": link.label.typeID.databaseValue, "toId": to.databaseValue,
                    "role": RecordRepository.cleaned(link.role).databaseValue, "isCurrent": true.databaseValue, "createdAt": timestamp.databaseValue,
                ], into: "link", db)
                undo.removing.insert(.init(.link, linkID))
            }
        }
        try progress(1)
        return undo
    }

    private static func insert(_ values: [String: DatabaseValue], into table: String, _ db: Database) throws {
        let columns = values.keys.sorted()
        try db.cachedStatement(sql: "INSERT INTO \(table) (\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))")
            .execute(arguments: StatementArguments(columns.map { values[$0]! }))
    }
}
