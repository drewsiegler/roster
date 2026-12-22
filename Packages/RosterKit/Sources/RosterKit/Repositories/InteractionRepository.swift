import Foundation
import GRDB

public enum LogError: Error, Equatable {
    case noParticipants
    /// It would make someone look recently contacted before they were.
    case inTheFuture
    case invalidDate, emptyName
    /// The entry being edited isn't there any more.
    case gone
}

/// Reads and changes the log. Every change gives back the change that undoes it.
public struct InteractionRepository: Sendable {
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

    /// What a record took part in, newest first.
    public func interactions(of id: String) throws -> [Interaction] {
        try database.read { try Self.fetchInteractions($0, of: id) }
    }

    // MARK: Changing

    /// Saves a new entry, or changes the one it's editing. It also makes any new records in it, sets its follow-ups and
    /// links its attendees. All of that happens, or none of it, and undoing it takes all of it back.
    @discardableResult
    public func save(_ draft: LogDraft) throws -> LogChange {
        let details = try checked(draft.details)
        let followUp = try draft.followUp.map { try RecordRepository.checked($0) }
        for case .new(_, let name, _) in draft.participants where RecordRepository.cleaned(name) == nil { throw LogError.emptyName }

        return try database.pool.write { db in
            let old = try draft.editing.map { id in
                guard let old = try Self.entry(id, db) else { throw LogError.gone }
                return old
            }
            let (ids, made) = try makeRecords(for: draft.participants, db)
            guard !ids.isEmpty else { throw LogError.noParticipants }

            var change = LogChange()
            let entry = LogChange.Entry(
                id: old?.id ?? UUID().uuidString, details: details, createdAt: old?.createdAt ?? timestamp, participants: Set(ids.values))
            if entry != old { change.steps = [.init(from: old, to: entry)] }
            if let followUp {
                change.followUps = try RecordRepository.change(to: followUp, for: draft.followUpFor.compactMap { ids[$0] }, db)
            }
            if draft.addsAttendees { change.links = try attendees(Array(Set(ids.values)), db) }
            var undo = try apply(change, db)
            undo.records = made
            return undo
        }
    }

    /// Takes an entry away from everyone who was in it.
    @discardableResult
    public func delete(_ id: String) throws -> LogChange {
        try database.pool.write { db in
            guard let entry = try Self.entry(id, db) else { return LogChange() }
            return try apply(LogChange(steps: [.init(from: entry, to: nil)]), db)
        }
    }

    /// Runs a change that another call gave back.
    func apply(_ change: LogChange) throws -> LogChange {
        try database.pool.write { try apply(change, $0) }
    }

    /// Skips whatever can't be done any more, because someone is gone.
    private func apply(_ change: LogChange, _ db: Database) throws -> LogChange {
        var undo = LogChange()
        // New records go in before the entry they're in, and come out after it.
        if !change.records.adding.isEmpty { undo.records = try change.records.apply(db) }
        for step in change.steps {
            guard let id = (step.to ?? step.from)?.id else { continue }
            let old = try Self.entry(id, db)
            if var entry = step.to {
                let sql = "SELECT id FROM record WHERE id IN (SELECT value FROM json_each(?))"
                entry.participants = try String.fetchSet(db, sql: sql, arguments: [RecordRepository.json(Array(entry.participants))])
                // Nobody could ever find an entry with no one in it.
                guard !entry.participants.isEmpty else { continue }
                try write(entry, db)
                undo.steps.append(.init(from: entry, to: old))
            } else if old != nil {
                try db.execute(sql: "DELETE FROM interaction WHERE id = ?", arguments: [id])
                undo.steps.append(.init(from: nil, to: old))
            }
        }
        undo.followUps = try RecordRepository(database, now: now).apply(change.followUps, db)
        if !change.links.isEmpty { undo.links = try LinkRepository(database, now: now).apply(change.links, db) }
        if !change.records.removing.isEmpty { undo.records = try change.records.apply(db) }
        return undo
    }

    private func write(_ entry: LogChange.Entry, _ db: Database) throws {
        let details = entry.details
        // An update and not a replacement, which would take the participants and the search words along.
        try db.execute(
            sql: """
                INSERT INTO interaction (id, type, occurredAt, summary, body, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET type = excluded.type, occurredAt = excluded.occurredAt, summary = excluded.summary,
                  body = excluded.body, updatedAt = excluded.updatedAt
                """,
            arguments: [entry.id, details.type, details.occurredAt, details.summary, details.body, entry.createdAt, timestamp])
        let ids = RecordRepository.json(Array(entry.participants))
        try db.execute(
            sql: "DELETE FROM interactionParticipant WHERE interactionId = ? AND recordId NOT IN (SELECT value FROM json_each(?))",
            arguments: [entry.id, ids])
        try db.execute(
            sql: "INSERT OR IGNORE INTO interactionParticipant (interactionId, recordId) SELECT ?, value FROM json_each(?)",
            arguments: [entry.id, ids])
    }

    // MARK: Helpers

    private var timestamp: String { Timestamp.string(from: now()) }

    private func checked(_ details: InteractionDetails) throws -> InteractionDetails {
        guard let date = Timestamp.date(from: details.occurredAt) else { throw LogError.invalidDate }
        guard Timestamp.day(from: date, in: zone) <= Timestamp.day(from: now(), in: zone) else { throw LogError.inTheFuture }
        return InteractionDetails(
            type: details.type, occurredAt: Timestamp.string(from: date), summary: RecordRepository.cleaned(details.summary) ?? details.type.title,
            body: details.body.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Each participant's record, leaving out any that are gone. New ones are made here.
    ///
    /// - Returns: The records' IDs, and what takes the new ones out again.
    private func makeRecords(for participants: [Participant], _ db: Database) throws -> ([Participant: String], undo: RowsChange) {
        let known = participants.compactMap { if case .record(let id) = $0 { id } else { nil } }
        let sql = "SELECT id FROM record WHERE id IN (SELECT value FROM json_each(?))"
        var ids = Dictionary(
            uniqueKeysWithValues: try String.fetchSet(db, sql: sql, arguments: [RecordRepository.json(known)]).map { (Participant.record($0), $0) })
        var making = RowsChange()
        for participant in participants where ids[participant] == nil {
            guard case .new(let kind, let name, let email) = participant else { continue }
            let id = UUID().uuidString
            let address = RecordField.fields(for: kind).contains(.email) ? RecordRepository.cleaned(email) : nil
            making.adding[.init(.record, id)] = [
                "id": id.databaseValue, "kind": kind.databaseValue, "name": RecordRepository.cleaned(name)!.databaseValue, "email": address.databaseValue,
                "createdAt": timestamp.databaseValue, "updatedAt": timestamp.databaseValue,
            ]
            ids[participant] = id
        }
        return (ids, try making.apply(db))
    }

    /// Every person linked to every event. `LinkRepository` leaves alone the ones who are linked already.
    private func attendees(_ ids: [String], _ db: Database) throws -> LinkChange {
        let sql = "SELECT id, kind FROM record WHERE kind IN ('person', 'event') AND id IN (SELECT value FROM json_each(?))"
        let records = try Row.fetchAll(db, sql: sql, arguments: [RecordRepository.json(ids)]).map { ($0[0] as String, $0[1] as RecordKind) }
        let events = records.filter { $0.1 == .event }.map(\.0)
        return LinkChange(adding: records.filter { $0.1 == .person }.flatMap { person, _ in
            events.map {
                LinkChange.Link(
                    id: UUID().uuidString, fromID: person, typeID: BuiltInLinkType.attended.id, toID: $0, details: LinkDetails(), createdAt: timestamp)
            }
        })
    }

    private static let columns = "interaction.id, interaction.type, interaction.occurredAt, interaction.summary, interaction.body"

    private static func details(_ row: Row) -> InteractionDetails {
        InteractionDetails(type: row[1], occurredAt: row[2], summary: row[3], body: row[4])
    }

    private static func entry(_ id: String, _ db: Database) throws -> LogChange.Entry? {
        guard let row = try Row.fetchOne(db, sql: "SELECT \(columns), createdAt FROM interaction WHERE id = ?", arguments: [id]) else { return nil }
        let participants = try String.fetchSet(db, sql: "SELECT recordId FROM interactionParticipant WHERE interactionId = ?", arguments: [id])
        return LogChange.Entry(id: id, details: details(row), createdAt: row[5], participants: participants)
    }

    private static func fetchInteractions(_ db: Database, of id: String) throws -> [Interaction] {
        var participants: [String: [RecordMatch]] = [:]
        // Each record is read once, however many entries it's in.
        let records = try Row.fetchAll(
            db, sql: """
                SELECT \(RecordMatch.columns(of: "record")) FROM record WHERE id IN (
                  SELECT recordId FROM interactionParticipant WHERE interactionId IN (SELECT interactionId FROM interactionParticipant WHERE recordId = ?))
                ORDER BY ifnull(record.sortName, record.name) COLLATE \(DatabaseCollation.localizedStandardCompare.name), record.id
                """, arguments: [id]).map { RecordMatch(row: $0) }
        let positions = Dictionary(uniqueKeysWithValues: records.enumerated().map { ($1.id, $0) })
        let pairs = try Row.fetchCursor(
            db, sql: """
                SELECT interactionId, recordId FROM interactionParticipant
                WHERE interactionId IN (SELECT interactionId FROM interactionParticipant WHERE recordId = ?)
                """, arguments: [id])
        var found: [String: [Int]] = [:]
        while let pair = try pairs.next() {
            if let position = positions[pair[1]] { found[pair[0], default: []].append(position) }
        }
        for (id, positions) in found { participants[id] = positions.sorted().map { records[$0] } }
        return try Row.fetchAll(
            db, sql: """
                SELECT \(columns) FROM interaction JOIN interactionParticipant ON interactionId = interaction.id WHERE recordId = ?
                ORDER BY occurredAt DESC, createdAt DESC, interaction.id
                """, arguments: [id]).map { Interaction(id: $0[0], details: details($0), participants: participants[$0[0]] ?? []) }
    }
}
