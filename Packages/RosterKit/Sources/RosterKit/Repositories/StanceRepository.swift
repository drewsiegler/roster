import Foundation
import GRDB

/// Where people and orgs stand on issues. Nothing here changes a stance: a new one goes on top of the old ones.
public struct StanceRepository: Sendable {
    private let database: AppDatabase
    private let now: @Sendable () -> Date
    private let zone: TimeZone

    /// - Parameter zone: Where the day changes.
    public init(_ database: AppDatabase, now: @escaping @Sendable () -> Date = { .now }, zone: TimeZone = .autoupdatingCurrent) {
        self.database = database
        self.now = now
        self.zone = zone
    }

    // MARK: Reading

    /// Every issue in name order, with the ones in the Archive.
    public func issues() throws -> [RecordMatch] { try database.pool.read(Self.fetchIssues) }

    public func observeIssues() -> AsyncThrowingStream<[RecordMatch], any Error> {
        database.observe(["record", "recordTag", "tag"]) { try Self.fetchIssues($0) }
    }

    /// All of a record's stances, newest first.
    public func history(of recordID: String) throws -> [Stance] { try database.pool.read { try Self.fetchHistory($0, of: recordID) } }

    public func observeHistory(of recordID: String) -> AsyncThrowingStream<[Stance], any Error> {
        database.observe(["stance", "record", "recordTag", "tag"]) { try Self.fetchHistory($0, of: recordID) }
    }

    /// Where everyone stands on an issue, by record ID. Whoever isn't in it is Unknown.
    public func current(on issueID: String) throws -> [String: StanceLevel] { try database.pool.read { try CurrentStance.all($0, on: issueID) } }

    /// The same for several issues, by issue ID, now and after every change. Ends when Roster locks.
    public func observeCurrent(on issueIDs: [String]) -> AsyncThrowingStream<[String: [String: StanceLevel]], any Error> {
        database.observe(["stance"]) { db in
            try Dictionary(uniqueKeysWithValues: Set(issueIDs).map { ($0, try CurrentStance.all(db, on: $0)) })
        }
    }

    // MARK: Changing

    /// Adds a stance for each record that didn't have it on that day. With a note, it's added either way.
    ///
    /// - Parameter day: Like `2026-12-19`. Nil for today.
    @discardableResult
    public func set(_ level: StanceLevel, on issueID: String, for ids: [String], note: String? = nil, day: String? = nil) throws -> StanceChange {
        try set(level, on: .existing(issueID), for: ids, note: note, day: day)
    }

    /// - Parameter issue: A new one is made only if none has its name. Undoing takes it back along with the stances.
    @discardableResult
    public func set(_ level: StanceLevel, on issue: IssueChoice, for ids: [String], note: String? = nil, day: String? = nil) throws -> StanceChange {
        let today = Timestamp.day(from: now(), in: zone), day = day ?? today
        guard Timestamp.isDay(day) else { throw StanceError.invalidDate }
        guard day <= today else { throw StanceError.inTheFuture }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let note = trimmed.isEmpty ? nil : trimmed

        return try database.pool.write { db in
            let (issueID, issues) = try find(issue, db)
            let kinds = try Self.kinds(of: ids, db)
            guard kinds.values.allSatisfy(\.hasStances) else { throw StanceError.wrongKind }
            let current = note == nil ? try CurrentStance.all(db, on: issueID, asOf: day, of: ids) : [:]
            let createdAt = Timestamp.string(from: now())
            let added = kinds.keys.filter { current[$0] != level }.map {
                StanceChange.Entry(id: UUID().uuidString, recordID: $0, issueID: issueID, level: level, note: note, recordedOn: day, createdAt: createdAt)
            }
            return try apply(StanceChange(added: added, issues: issues), db)
        }
    }

    /// Takes one out of the history.
    @discardableResult
    public func delete(_ id: String) throws -> StanceChange {
        try database.pool.write { db in
            guard let entry = try Self.entry(id, db) else { return .none }
            return try apply(StanceChange(removed: [entry]), db)
        }
    }

    /// Runs a change that another call gave back.
    func apply(_ change: StanceChange) throws -> StanceChange { try database.pool.write { try apply(change, $0) } }

    /// Skips whatever can't be done any more, because it's gone.
    private func apply(_ change: StanceChange, _ db: Database) throws -> StanceChange {
        var undo = StanceChange()
        for entry in change.removed {
            try db.cachedStatement(sql: "DELETE FROM stance WHERE id = ?").execute(arguments: [entry.id])
            if db.changesCount > 0 { undo.added.append(entry) }
        }
        // An issue goes in before its stances, and comes out after them.
        undo.issues = try change.issues.apply(db)
        let insert = try db.cachedStatement(sql: """
            INSERT OR IGNORE INTO stance (id, recordId, issueId, level, note, recordedOn, createdAt)
            SELECT ?, ?, ?, ?, ?, ?, ? WHERE EXISTS (SELECT 1 FROM record WHERE id = ?) AND EXISTS (SELECT 1 FROM record WHERE id = ?)
            """)
        for entry in change.added {
            try insert.execute(arguments: [
                entry.id, entry.recordID, entry.issueID, entry.level.rawValue, entry.note, entry.recordedOn, entry.createdAt,
                entry.recordID, entry.issueID,
            ])
            if db.changesCount > 0 { undo.removed.append(entry) }
        }
        if !undo.isEmpty {
            try db.execute(
                sql: "UPDATE record SET updatedAt = ? WHERE id IN (SELECT value FROM json_each(?))",
                arguments: [Timestamp.string(from: now()), RecordRepository.json(Array(undo.recordIDs))])
        }
        return undo
    }

    // MARK: Helpers

    /// - Returns: The issue's ID, and what makes it if it isn't there yet.
    private func find(_ issue: IssueChoice, _ db: Database) throws -> (id: String, making: RowsChange) {
        switch issue {
        case .existing(let id):
            guard let kind = try RecordKind.fetchOne(db, sql: "SELECT kind FROM record WHERE id = ?", arguments: [id]) else { throw StanceError.gone }
            guard kind == .issue else { throw StanceError.wrongKind }
            return (id, .none)
        case .new(let name):
            guard let name = RecordRepository.cleaned(name) else { throw StanceError.emptyName }
            let same = try Self.fetchIssues(db).filter { $0.name.readsAs == name.readsAs }
            if let match = same.first(where: { !$0.isArchived }) { return (match.id, .none) }
            guard same.isEmpty else { throw StanceError.inTheArchive }
            let id = UUID().uuidString, timestamp = Timestamp.string(from: now()).databaseValue
            var making = RowsChange()
            making.adding[.init(.record, id)] = [
                "id": id.databaseValue, "kind": RecordKind.issue.databaseValue, "name": name.databaseValue, "createdAt": timestamp, "updatedAt": timestamp,
            ]
            return (id, making)
        }
    }

    private static let byName = "ifnull(record.sortName, record.name) COLLATE \(DatabaseCollation.localizedStandardCompare.name), record.id"

    private static func fetchIssues(_ db: Database) throws -> [RecordMatch] {
        try Row.fetchAll(db, sql: "SELECT \(RecordMatch.columns(of: "record")) FROM record WHERE kind = 'issue' ORDER BY \(byName)").map { RecordMatch(row: $0) }
    }

    private static func fetchHistory(_ db: Database, of recordID: String) throws -> [Stance] {
        let start = RecordMatch.columnCount
        return try Row.fetchAll(
            db, sql: """
                SELECT \(RecordMatch.columns(of: "record")), stance.id, stance.level, stance.note, stance.recordedOn, stance.createdAt
                FROM stance JOIN record ON record.id = stance.issueId WHERE stance.recordId = ?
                ORDER BY stance.recordedOn DESC, stance.createdAt DESC, stance.rowid DESC
                """, arguments: [recordID]
        ).compactMap { row in
            StanceLevel(rawValue: row[start + 1]).map {
                Stance(id: row[start], recordID: recordID, issue: RecordMatch(row: row), level: $0, note: row[start + 2], recordedOn: row[start + 3], createdAt: row[start + 4])
            }
        }
    }

    /// Leaves out records that are gone.
    private static func kinds(of ids: [String], _ db: Database) throws -> [String: RecordKind] {
        let rows = try Row.fetchAll(
            db, sql: "SELECT id, kind FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [RecordRepository.json(ids)])
        return Dictionary(uniqueKeysWithValues: rows.map { ($0[0], $0[1]) })
    }

    private static func entry(_ id: String, _ db: Database) throws -> StanceChange.Entry? {
        let sql = "SELECT id, recordId, issueId, level, note, recordedOn, createdAt FROM stance WHERE id = ?"
        guard let row = try Row.fetchOne(db, sql: sql, arguments: [id]), let level = StanceLevel(rawValue: row[3]) else { return nil }
        return .init(id: row[0], recordID: row[1], issueID: row[2], level: level, note: row[4], recordedOn: row[5], createdAt: row[6])
    }
}

extension RecordKind {
    /// True for people and orgs, which can stand somewhere on an issue.
    public var hasStances: Bool { self == .person || self == .org }
}
