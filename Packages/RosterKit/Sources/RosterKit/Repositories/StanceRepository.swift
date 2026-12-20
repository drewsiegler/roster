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

    /// - Parameters:
    ///   - kind: Only people, or only orgs.
    ///   - tagID: Only records with this tag.
    ///   - today: Links that ended before this day don't count.
    public func spectrum(of issueID: String, kind: RecordKind? = nil, tagID: String? = nil, today: String) throws -> Spectrum {
        try database.pool.read { try Self.fetchSpectrum($0, of: issueID, kind: kind, tagID: tagID, today: today) }
    }

    public func observeSpectrum(
        of issueID: String, kind: RecordKind? = nil, tagID: String? = nil, today: String
    ) -> AsyncThrowingStream<Spectrum, any Error> {
        database.observe(["stance", "link", "record", "recordTag", "tag"]) {
            try Self.fetchSpectrum($0, of: issueID, kind: kind, tagID: tagID, today: today)
        }
    }

    // MARK: Changing

    /// Adds a stance for each record that didn't have it on that day. With a note, it's added either way.
    ///
    /// - Parameter day: Like `2026-12-19`. Nil for today.
    @discardableResult
    public func set(_ level: StanceLevel, on issueID: String, for ids: [String], note: String? = nil, day: String? = nil) throws -> StanceChange {
        let today = Timestamp.day(from: now(), in: zone), day = day ?? today
        guard Timestamp.isDay(day) else { throw StanceError.invalidDate }
        guard day <= today else { throw StanceError.inTheFuture }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let note = trimmed.isEmpty ? nil : trimmed

        return try database.pool.write { db in
            guard let kind = try RecordKind.fetchOne(db, sql: "SELECT kind FROM record WHERE id = ?", arguments: [issueID]) else { throw StanceError.gone }
            let kinds = try Self.kinds(of: ids, db)
            guard kind == .issue, kinds.values.allSatisfy(\.hasStances) else { throw StanceError.wrongKind }
            let current = note == nil ? try CurrentStance.all(db, on: issueID, asOf: day, of: ids) : [:]
            let createdAt = Timestamp.string(from: now())
            let added = kinds.keys.filter { current[$0] != level }.map {
                StanceChange.Entry(id: UUID().uuidString, recordID: $0, issueID: issueID, level: level, note: note, recordedOn: day, createdAt: createdAt)
            }
            return try apply(StanceChange(added: added), db)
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

    private static func fetchSpectrum(_ db: Database, of issueID: String, kind: RecordKind?, tagID: String?, today: String) throws -> Spectrum {
        let current = try CurrentStance.all(db, on: issueID)
        // People and orgs are on either end of a link. Campaigns and events are always the ones that are about something.
        let linked = try String.fetchSet(
            db, sql: """
                WITH now AS MATERIALIZED (SELECT fromId, toId, typeId FROM link WHERE isCurrent = 1 AND (endedOn IS NULL OR endedOn >= :today)),
                about AS MATERIALIZED (SELECT :issue AS id UNION SELECT fromId FROM now WHERE toId = :issue AND typeId = :about)
                SELECT fromId FROM now WHERE toId IN about UNION SELECT toId FROM now WHERE fromId IN about
                """, arguments: ["issue": issueID, "today": today, "about": BuiltInLinkType.about.id])

        var conditions = ["record.kind IN ('person', 'org')", "record.archivedAt IS NULL", "record.id IN (SELECT value FROM json_each(:ids))"]
        var arguments: StatementArguments = ["ids": RecordRepository.json(Array(linked.union(current.keys)))]
        if let kind {
            conditions.append("record.kind = :kind")
            arguments += ["kind": kind]
        }
        if let tagID {
            conditions.append("record.id IN (SELECT recordId FROM recordTag WHERE tagId = :tag)")
            arguments += ["tag": tagID]
        }
        var found = try Row.fetchAll(
            db, sql: "SELECT record.id, record.kind, record.name, NULL, 0 FROM record WHERE \(conditions.joined(separator: " AND ")) ORDER BY \(byName)",
            arguments: arguments).map { RecordMatch(row: $0) }
        try addDetails(to: &found, db)

        var spectrum = Spectrum()
        for match in found {
            if let level = current[match.id] { spectrum.members[level, default: []].append(match) } else { spectrum.unknown.append(match) }
        }
        return spectrum
    }

    /// Only the ones that share a name need something to tell them apart. For everyone, it would take longer than the rest.
    private static func addDetails(to matches: inout [RecordMatch], _ db: Database) throws {
        let same = Dictionary(grouping: matches.indices) { matches[$0].name.readsAs }.values.filter { $0.count > 1 }.joined()
        guard !same.isEmpty else { return }
        let rows = try Row.fetchAll(
            db, sql: "SELECT \(RecordMatch.columns(of: "record")) FROM record WHERE id IN (SELECT value FROM json_each(?))",
            arguments: [RecordRepository.json(same.map { matches[$0].id })])
        let details = Dictionary(uniqueKeysWithValues: rows.map { RecordMatch(row: $0) }.map { ($0.id, $0.detail) })
        for index in same { matches[index].detail = details[matches[index].id] ?? nil }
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
