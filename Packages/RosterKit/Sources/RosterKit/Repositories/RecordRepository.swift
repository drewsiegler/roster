import Foundation
import GRDB

public enum RecordError: Error, Equatable {
    case emptyName
    /// The record's kind has no such field, or the field can't be set this way.
    case fieldDoesNotApply
    case unknownLevel
    /// A date or status that isn't in the right form.
    case invalidValue
    /// Only archived records can be deleted forever.
    case notArchived
}

/// Reads and changes records. A change to several records happens to all of them or to none, and gives back the change
/// that undoes it.
public struct RecordRepository: Sendable {
    let database: AppDatabase
    private let now: @Sendable () -> Date

    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }) {
        self.database = database
        self.now = now
    }

    var timestamp: String { Timestamp.string(from: now()) }

    // MARK: Reading

    /// Every record's name, to find records by.
    public func nameIndex(includingArchived: Bool) throws -> NameIndex {
        let sql = """
            SELECT \(RecordMatch.columns(of: "record")), record.email FROM record
            \(includingArchived ? "" : "WHERE record.archivedAt IS NULL")
            ORDER BY ifnull(record.sortName, record.name) COLLATE \(DatabaseCollation.localizedStandardCompare.name), record.id
            """
        return try database.read { db in
            NameIndex(try Array(Row.fetchCursor(db, sql: sql).map { .init(RecordMatch(row: $0), email: $0[RecordMatch.columnCount]) }))
        }
    }

    /// Records the way a sheet shows them, with the follow-ups they have now. Any that are gone are left out.
    public func matches(_ ids: [String]) throws -> [String: (match: RecordMatch, followUp: FollowUp?)] {
        let sql = "SELECT \(RecordMatch.columns(of: "record")), followUpOn, followUpNote FROM record WHERE id IN (SELECT value FROM json_each(?))"
        return try database.read { db in
            Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: sql, arguments: [Self.json(ids)]).map { row in
                let day: String? = row[RecordMatch.columnCount]
                return (row[0], (RecordMatch(row: row), day.map { FollowUp(on: $0, note: row[RecordMatch.columnCount + 1]) }))
            })
        }
    }

    /// Every record with one of these emails, by the email in lowercase, the Archive too. It looks at the email, which can be
    /// more than one, and at the ones under "Other contact info" in the notes.
    public func matches(withEmails emails: Set<String>) throws -> [String: [RecordMatch]] {
        let wanted = Set(emails.map { $0.lowercased() })
        let sql = """
            SELECT \(RecordMatch.columns(of: "record")), record.email, record.notes FROM record
            WHERE record.email IS NOT NULL OR record.notes LIKE '%Other contact info%'
            ORDER BY ifnull(record.sortName, record.name) COLLATE \(DatabaseCollation.localizedStandardCompare.name), record.id
            """
        return try database.read { db in
            var found: [String: [RecordMatch]] = [:]
            let rows = try Row.fetchCursor(db, sql: sql)
            while let row = try rows.next() {
                let email: String? = row[RecordMatch.columnCount], notes: String? = row[RecordMatch.columnCount + 1]
                let listed = DuplicateFinder.listed(.email, in: notes ?? "").joined(separator: " ")
                let theirs = Set("\(email ?? "") \(listed)".lowercased().split { $0.isWhitespace || ",;/|<>()".contains($0) }.map(String.init))
                for email in theirs.intersection(wanted) { found[email, default: []].append(RecordMatch(row: row)) }
            }
            return found
        }
    }

    public func record(id: String) throws -> Record? {
        try database.read { try Self.fetchRecord($0, id: id) }
    }

    static func fetchRecord(_ db: Database, id: String) throws -> Record? {
        let sql = "SELECT \(RecordRow.columns), record.notes FROM record WHERE id = ?"
        guard let row = try Row.fetchOne(db, sql: sql, arguments: [id]) else { return nil }
        var rows = [RecordRow(row: row)]
        try RecordRow.addTags(to: &rows, db)
        rows[0].lastContactAt = try LastContact.of(id, db)
        return Record(row: rows[0], notes: row[RecordRow.columnCount])
    }

    /// Both ladders for orgs, from most opposed to most engaged.
    public func engagementLevels(for kind: RecordKind) throws -> [EngagementLevel] {
        try database.read { try LadderRepository.fetchLevels($0).filter { $0.kind == kind } }
    }

    // MARK: Creating and editing

    public func create(_ kind: RecordKind, name: String) throws -> Record {
        guard let name = Self.cleaned(name) else { throw RecordError.emptyName }
        return try database.pool.write { db in
            let id = try Self.insert(kind, name: name, at: timestamp, db)
            return try Self.fetchRecord(db, id: id)!
        }
    }

    /// - Parameter name: Already cleaned.
    /// - Returns: The new record's ID.
    static func insert(_ kind: RecordKind, name: String, at timestamp: String, _ db: Database) throws -> String {
        let id = UUID().uuidString
        try db.execute(
            sql: "INSERT INTO record (id, kind, name, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?)",
            arguments: [id, kind, name, timestamp, timestamp])
        return id
    }

    /// Sets a text, date or status field. Blank text clears it.
    @discardableResult
    public func setText(_ value: String?, of field: RecordField, for ids: [String]) throws -> RecordChange {
        let value = Self.cleaned(value)
        if field == .name, value == nil { throw RecordError.emptyName }
        return try database.pool.write { db in
            for kind in try Self.kinds(db, ids) {
                try Self.check(value, of: field, for: kind)
            }
            return try set(db, field.column!, to: value, for: ids)
        }
    }

    @discardableResult
    public func setNotes(_ notes: String, for id: String) throws -> RecordChange {
        try database.pool.write { try set($0, "notes", to: notes, for: [id]) }
    }

    /// - Parameter rank: Negative for the orgs' adversarial ladder. Nil for no level.
    @discardableResult
    public func setEngagement(_ rank: Int?, for ids: [String]) throws -> RecordChange {
        try database.pool.write { db in
            for kind in try Self.kinds(db, ids) {
                guard RecordField.fields(for: kind).contains(.engagement) else { throw RecordError.fieldDoesNotApply }
                let sql = "SELECT EXISTS (SELECT 1 FROM engagementLevel WHERE kind = ? AND rank = ?)"
                if let rank, try Bool.fetchOne(db, sql: sql, arguments: [kind, rank]) != true {
                    throw RecordError.unknownLevel
                }
            }
            return try set(db, "engagementRank", to: rank, for: ids)
        }
    }

    /// Runs a change that another call gave back.
    @discardableResult
    public func apply(_ change: RecordChange) throws -> RecordChange {
        try database.pool.write { try set($0, change.column, to: change.values) }
    }

    // MARK: Archiving and deleting

    @discardableResult
    public func archive(_ ids: [String]) throws -> RecordChange {
        try database.pool.write { db in
            // Records in the Archive keep the date they went in.
            let sql = "SELECT id FROM record WHERE id IN (SELECT value FROM json_each(?)) AND archivedAt IS NULL"
            return try set(db, "archivedAt", to: timestamp, for: try String.fetchAll(db, sql: sql, arguments: [Self.json(ids)]))
        }
    }

    @discardableResult
    public func restore(_ ids: [String]) throws -> RecordChange {
        try database.pool.write { try set($0, "archivedAt", to: nil, for: ids) }
    }

    /// Takes back a new record, as long as nothing has been put in it or linked to it.
    ///
    /// - Parameter record: The record the way `create` returned it.
    /// - Returns: False if it was kept. Deleting a record with anything in it has to go through the Archive.
    public func removeUntouched(_ record: Record) throws -> Bool {
        try database.pool.write { db in
            guard try Self.fetchRecord(db, id: record.id) == record else { return false }
            let used = """
                SELECT EXISTS (SELECT 1 FROM link WHERE :id IN (fromId, toId))
                OR EXISTS (SELECT 1 FROM stance WHERE :id IN (recordId, issueId))
                OR EXISTS (SELECT 1 FROM interactionParticipant WHERE recordId = :id)
                OR EXISTS (SELECT 1 FROM fieldValue WHERE recordId = :id)
                OR EXISTS (SELECT 1 FROM wikiLink WHERE recordId = :id)
                """
            if try Bool.fetchOne(db, sql: used, arguments: ["id": record.id]) == true { return false }
            try db.execute(sql: "DELETE FROM record WHERE id = ?", arguments: [record.id])
            return true
        }
    }

    /// What deleting these records forever would take with them.
    public func deletionSummary(for ids: [String]) throws -> DeletionSummary {
        let list = Self.json(ids)
        return try database.read { db in
            func count(_ table: String, _ columns: String...) throws -> Int {
                let condition = columns.map { "\($0) IN (SELECT value FROM json_each(:ids))" }.joined(separator: " OR ")
                return try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table) WHERE \(condition)", arguments: ["ids": list]) ?? 0
            }
            return DeletionSummary(
                records: try count("record", "id"),
                links: try count("link", "fromId", "toId"),
                stances: try count("stance", "recordId", "issueId"),
                customValues: try count("fieldValue", "recordId"),
                wikiLinks: try count("wikiLink", "recordId"),
                interactions: try Row
                    .fetchAll(db, sql: "SELECT summary, occurredAt FROM interaction WHERE \(Self.onlyTheirs) ORDER BY occurredAt DESC", arguments: ["ids": list])
                    .map { .init(summary: $0[0], occurredAt: $0[1]) })
        }
    }

    public func deleteForever(_ ids: [String]) throws {
        let list = Self.json(ids)
        try database.pool.write { db in
            let active = "SELECT EXISTS (SELECT 1 FROM record WHERE id IN (SELECT value FROM json_each(?)) AND archivedAt IS NULL)"
            if try Bool.fetchOne(db, sql: active, arguments: [list]) == true { throw RecordError.notArchived }
            try SearchIndex.deleteInBulk(db) {
                try db.execute(sql: "DELETE FROM interaction WHERE \(Self.onlyTheirs)", arguments: ["ids": list])
                // Links, stances, custom values, tags and wiki links go along through their foreign keys.
                try db.execute(sql: "DELETE FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [list])
            }
        }
    }

    /// Interactions that had at least one of these records in them, and nobody else.
    private static let onlyTheirs = """
        id IN (SELECT interactionId FROM interactionParticipant WHERE recordId IN (SELECT value FROM json_each(:ids)))
        AND id NOT IN (SELECT interactionId FROM interactionParticipant WHERE recordId NOT IN (SELECT value FROM json_each(:ids)))
        """

    // MARK: Helpers

    /// Trims the text and puts it on one line. Nil if nothing is left.
    static func cleaned(_ text: String?) -> String? {
        let lines = (text ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let line = lines.filter { !$0.isEmpty }.joined(separator: " ")
        return line.isEmpty ? nil : line
    }

    static func json(_ ids: [String]) -> String {
        String(decoding: try! JSONEncoder().encode(ids), as: UTF8.self)
    }

    private static func kinds(_ db: Database, _ ids: [String]) throws -> [RecordKind] {
        try RecordKind.fetchAll(
            db, sql: "SELECT DISTINCT kind FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [json(ids)])
    }

    private static func check(_ value: String?, of field: RecordField, for kind: RecordKind) throws {
        guard RecordField.fields(for: kind).contains(field) else { throw RecordError.fieldDoesNotApply }
        switch field.style(for: kind) {
        case .text: break
        case .date: if let value, !Timestamp.isDay(value) { throw RecordError.invalidValue }
        case .dateTime: if let value, Timestamp.date(from: value) == nil { throw RecordError.invalidValue }
        case .choice where field == .status: if let value, !RecordField.statuses.contains(value) { throw RecordError.invalidValue }
        case .choice, .tags, .readOnly: throw RecordError.fieldDoesNotApply
        }
    }

    private func set(_ db: Database, _ column: String, to value: (any DatabaseValueConvertible)?, for ids: [String]) throws -> RecordChange {
        let value = value?.databaseValue ?? .null
        return try set(db, column, to: Dictionary(ids.map { ($0, value) }) { first, _ in first })
    }

    /// Writes one column. Records that already have their value are left alone, so `updatedAt` only moves for real changes.
    ///
    /// - Returns: The old values.
    private func set(_ db: Database, _ column: String, to values: [String: DatabaseValue]) throws -> RecordChange {
        var old: [String: DatabaseValue] = [:]
        let sql = "SELECT id, \(column) FROM record WHERE id IN (SELECT value FROM json_each(?))"
        let rows = try Row.fetchCursor(db, sql: sql, arguments: [Self.json(Array(values.keys))])
        while let row = try rows.next() {
            let id: String = row[0]
            let value: DatabaseValue = row[1]
            if value != values[id] { old[id] = value }
        }
        for (value, ids) in Dictionary(grouping: old.keys, by: { values[$0]! }) {
            try db.execute(
                sql: "UPDATE record SET \(column) = ?, updatedAt = ? WHERE id IN (SELECT value FROM json_each(?))",
                arguments: [value, timestamp, Self.json(ids)])
        }
        return RecordChange(column: column, values: old)
    }
}
