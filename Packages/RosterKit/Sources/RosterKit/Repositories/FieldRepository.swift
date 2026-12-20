import Foundation
import GRDB

/// The columns Drew adds, and what's in them.
public struct FieldRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    // MARK: The columns

    /// Every kind's columns, in Drew's order.
    public func fields() throws -> [CustomField] { try database.pool.read(Self.fetchFields) }

    /// Adds a column after the others.
    ///
    /// - Returns: The column, with its names tidied.
    @discardableResult
    public func add(_ field: CustomField) throws -> CustomField {
        try database.pool.write { db in
            let field = try Self.checked(field, replacing: nil, among: try Self.fetchFields(db))
            try db.execute(
                sql: """
                    INSERT INTO fieldDefinition (id, kind, name, type, options, sortOrder)
                    SELECT ?, ?, ?, ?, ?, ifnull(max(sortOrder), 0) + 1 FROM fieldDefinition
                    """,
                arguments: [field.id, field.kind, field.name, field.type.rawValue, try Self.options(field)])
            return field
        }
    }

    /// Changes a column. Throws `doesNotApply` if it's gone.
    ///
    /// - Parameter losingChoices: Takes choices that aren't in it anymore off the records that have them. Otherwise that
    ///   throws `losesChoices`, so Drew can be asked.
    /// - Returns: The column, with its names tidied.
    @discardableResult
    public func save(_ field: CustomField, losingChoices: Bool = false) throws -> CustomField {
        try database.pool.write { db in
            let all = try Self.fetchFields(db)
            // Settings can delete a column while the main window is still changing it.
            guard let old = all.first(where: { $0.id == field.id }) else { throw FieldError.doesNotApply }
            let field = try Self.checked(field, replacing: old, among: all)
            try db.execute(
                sql: "UPDATE fieldDefinition SET name = ?, type = ?, options = ? WHERE id = ?",
                arguments: [field.name, field.type.rawValue, try Self.options(field), field.id])
            let left = Set(field.choices.map(\.id))
            try Self.takeOff(old.choices.filter { !left.contains($0.id) }, of: field, isAllowed: losingChoices, db)
            return field
        }
    }

    private static func options(_ field: CustomField) throws -> String? {
        field.type.hasChoices ? String(decoding: try JSONEncoder().encode(field.choices), as: UTF8.self) : nil
    }

    /// Moves a column among its kind's. Does nothing at the ends.
    public func move(_ id: String, by step: Int) throws {
        try database.pool.write { db in
            let all = try Self.fetchFields(db)
            guard let kind = all.first(where: { $0.id == id })?.kind else { return }
            var ids = all.filter { $0.kind == kind }.map(\.id)
            guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return }
            ids.insert(ids.remove(at: index), at: index + step)
            for (order, id) in ids.enumerated() {
                try db.execute(sql: "UPDATE fieldDefinition SET sortOrder = ? WHERE id = ?", arguments: [order + 1, id])
            }
        }
    }

    /// Deletes a column and everything in it.
    public func delete(_ id: String) throws {
        try database.pool.write { db in
            guard let field = try Self.fetchFields(db).first(where: { $0.id == id }) else { return }
            let delete = { try db.execute(sql: "DELETE FROM fieldDefinition WHERE id = ?", arguments: [id]) }
            // Its words have to leave the search index too.
            if field.type.isSearched, try Self.count(of: id, db) > 0 { try SearchIndex.deleteInBulk(db, delete) } else { try delete() }
        }
    }

    /// How many records have something in a column.
    public func countUsing(_ id: String) throws -> Int { try database.pool.read { try Self.count(of: id, $0) } }

    // MARK: Values

    /// What's in these columns, by column ID and then by record ID. Blank ones are left out.
    public func values(of fieldIDs: [String]) throws -> [String: [String: String]] {
        try database.pool.read { try Self.fetchValues($0, fieldIDs) }
    }

    /// The same, now and after every change. Ends when Roster locks.
    public func observeValues(of fieldIDs: [String]) -> AsyncThrowingStream<[String: [String: String]], any Error> {
        database.observe(["fieldValue"]) { try Self.fetchValues($0, fieldIDs) }
    }

    /// Everything in one record's columns, by column ID.
    public func values(ofRecord id: String) throws -> [String: String] {
        try database.pool.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT fieldId, value FROM fieldValue WHERE recordId = ?", arguments: [id])
            return Dictionary(uniqueKeysWithValues: rows.map { ($0[0], $0[1]) })
        }
    }

    /// - Parameter value: The way it's stored. Nil clears it.
    @discardableResult
    public func set(_ value: String?, of fieldID: String, for ids: [String]) throws -> FieldChange {
        try database.pool.write { db in
            guard let field = try Self.fetchFields(db).first(where: { $0.id == fieldID }) else { throw FieldError.doesNotApply }
            let others = "SELECT EXISTS (SELECT 1 FROM record WHERE id IN (SELECT value FROM json_each(?)) AND kind <> ?)"
            if try Bool.fetchOne(db, sql: others, arguments: [RecordRepository.json(ids), field.kind]) == true { throw FieldError.doesNotApply }
            let checked = try value.flatMap { try field.value(typed: $0, locale: Self.stored) }
            guard checked == value || field.type.isSearched || field.type == .url else { throw FieldError.invalidValue }
            return try write(Dictionary(ids.map { ($0, checked) }) { first, _ in first }, to: field, db)
        }
    }

    /// Runs a change that another call gave back. Whatever has been deleted since is left out.
    @discardableResult
    public func apply(_ change: FieldChange) throws -> FieldChange {
        try database.pool.write { db in
            guard let field = try Self.fetchFields(db).first(where: { $0.id == change.fieldID }) else { return .none }
            let left = try Set(String.fetchAll(
                db, sql: "SELECT id FROM record WHERE id IN (SELECT value FROM json_each(?))",
                arguments: [RecordRepository.json(Array(change.values.keys))]))
            let values = change.values.filter { left.contains($0.key) }
            return try write(field.type.hasChoices ? values.mapValues { field.value(choosing: field.choiceIDs(in: $0)) } : values, to: field, db)
        }
    }

    /// Records that already have their value are left alone, so `updatedAt` only moves for real changes.
    ///
    /// - Returns: The old values.
    private func write(_ values: [String: String?], to field: CustomField, _ db: Database) throws -> FieldChange {
        let ids = RecordRepository.json(Array(values.keys))
        let current = Dictionary(uniqueKeysWithValues: try Row.fetchAll(
            db, sql: "SELECT recordId, value FROM fieldValue WHERE fieldId = ? AND recordId IN (SELECT value FROM json_each(?))",
            arguments: [field.id, ids]).map { ($0[0] as String, $0[1] as String) })
        var old: [String: String?] = [:]
        for (id, value) in values where current[id] != value { old.updateValue(current[id], forKey: id) }

        for (value, ids) in Dictionary(grouping: old.keys, by: { values[$0]! }) {
            let ids = RecordRepository.json(ids)
            if let value {
                try db.execute(
                    sql: """
                        INSERT INTO fieldValue (recordId, fieldId, value) SELECT value, :field, :value FROM json_each(:ids) WHERE true
                        ON CONFLICT (recordId, fieldId) DO UPDATE SET value = excluded.value
                        """,
                    arguments: ["field": field.id, "value": value, "ids": ids])
            } else {
                try db.execute(
                    sql: "DELETE FROM fieldValue WHERE fieldId = ? AND recordId IN (SELECT value FROM json_each(?))", arguments: [field.id, ids])
            }
        }
        if !old.isEmpty {
            try db.execute(
                sql: "UPDATE record SET updatedAt = ? WHERE id IN (SELECT value FROM json_each(?))",
                arguments: [Timestamp.string(from: now()), RecordRepository.json(Array(old.keys))])
        }
        return FieldChange(fieldID: field.id, values: old)
    }

    // MARK: Helpers

    /// Stored numbers have a point, wherever Drew is.
    private static let stored = Locale(identifier: "en_US_POSIX")

    static func fetchFields(_ db: Database) throws -> [CustomField] {
        let kinds = RecordKind.allCases
        return try Row.fetchAll(db, sql: "SELECT id, kind, name, type, options FROM fieldDefinition ORDER BY sortOrder, id").compactMap { row in
            // Only a newer Roster could have made one that this one can't read.
            guard let type = FieldType(rawValue: row[3]) else { return nil }
            let options: String? = row[4]
            let choices = options.flatMap { try? JSONDecoder().decode([CustomField.Choice].self, from: Data($0.utf8)) } ?? []
            return CustomField(id: row[0], kind: row[1], name: row[2], type: type, choices: choices)
        }
        .sorted { kinds.firstIndex(of: $0.kind)! < kinds.firstIndex(of: $1.kind)! }
    }

    private static func fetchValues(_ db: Database, _ fieldIDs: [String]) throws -> [String: [String: String]] {
        var values: [String: [String: String]] = [:]
        for id in Set(fieldIDs) {
            var found: [String: String] = [:]
            let rows = try Row.fetchCursor(db, sql: "SELECT recordId, value FROM fieldValue WHERE fieldId = ?", arguments: [id])
            while let row = try rows.next() { found[row[0]] = row[1] }
            values[id] = found
        }
        return values
    }

    private static func count(of id: String, _ db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT count(*) FROM fieldValue WHERE fieldId = ?", arguments: [id]) ?? 0
    }

    /// The records that have any of these choices, and what's in the column now.
    private static func using(_ choices: [String], of field: CustomField, _ db: Database) throws -> [(recordID: String, value: String)] {
        let isAny = field.type == .multiChoice
            ? "EXISTS (SELECT 1 FROM json_each(fieldValue.value) WHERE value IN (SELECT value FROM json_each(:choices)))"
            : "value IN (SELECT value FROM json_each(:choices))"
        return try Row.fetchAll(
            db, sql: "SELECT recordId, value FROM fieldValue WHERE fieldId = :field AND \(isAny)",
            arguments: ["field": field.id, "choices": RecordRepository.json(choices)]).map { ($0[0], $0[1]) }
    }

    /// - Parameter field: Without the choices that go.
    private static func takeOff(_ removed: [CustomField.Choice], of field: CustomField, isAllowed: Bool, _ db: Database) throws {
        var used: [(recordID: String, value: String)] = []
        if !removed.isEmpty { used = try using(removed.map(\.id), of: field, db) }
        if !used.isEmpty, !isAllowed { throw FieldError.losesChoices(removed.map(\.name), count: used.count) }
        for (id, value) in used {
            if let left = field.value(choosing: field.choiceIDs(in: value)) {
                try db.execute(sql: "UPDATE fieldValue SET value = ? WHERE recordId = ? AND fieldId = ?", arguments: [left, id, field.id])
            } else {
                try db.execute(sql: "DELETE FROM fieldValue WHERE recordId = ? AND fieldId = ?", arguments: [id, field.id])
            }
        }
    }

    private static func checked(_ field: CustomField, replacing old: CustomField?, among all: [CustomField]) throws -> CustomField {
        var field = field
        guard let name = tidied(field.name) else { throw FieldError.emptyName }
        field.name = name
        if let old {
            guard old.kind == field.kind else { throw FieldError.doesNotApply }
            guard old.type.canBecome(field.type) else { throw FieldError.typeCannotChange }
        }
        let others = all.filter { $0.kind == field.kind && $0.id != field.id }.map(\.name)
        let own = RecordField.fields(for: field.kind).map(\.title) + ["Notes"]
        guard !(others + own).map(\.readsAs).contains(name.readsAs) else { throw FieldError.nameTaken }

        guard field.type.hasChoices else {
            field.choices = []
            return field
        }
        field.choices = field.choices.compactMap { choice in tidied(choice.name).map { .init(id: choice.id, name: $0) } }
        guard !field.choices.isEmpty else { throw FieldError.noChoices }
        guard Set(field.choices.map(\.name.readsAs)).count == field.choices.count else { throw FieldError.choiceTaken }
        return field
    }

    /// On one line, with one space between words. Nil if nothing is left.
    private static func tidied(_ name: String) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? nil : words.joined(separator: " ")
    }
}
