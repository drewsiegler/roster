import Foundation
import GRDB

/// Keeps what's half done in a sheet while Roster is locked. It's in the encrypted database like everything else.
public struct DraftRepository: Sendable {
    /// The sheet it's from.
    public enum Kind: String, Sendable {
        case log, stance, followUp
    }

    private let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    // MARK: Reading

    /// Nil if there isn't one, or if it can't be read any more. Anyone who is gone is left out, and a draft that was
    /// editing an entry that's gone becomes a new entry.
    public func load() throws -> LogDraft? {
        try database.pool.read { db in
            guard var draft: LogDraft = try Self.read(.log, db) else { return nil }
            let left = try Self.left(of: draft.participants.compactMap { if case .record(let id) = $0 { id } else { nil } }, db)
            draft.participants.removeAll { if case .record(let id) = $0 { !left.contains(id) } else { false } }
            draft.followUpFor.formIntersection(draft.participants)
            if let id = draft.editing, try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM interaction WHERE id = ?)", arguments: [id]) != true {
                draft.editing = nil
            }
            return draft
        }
    }

    /// Nil if there isn't one, or if everyone it was for is gone. An issue that's gone has to be chosen again, and so does
    /// the stance on it.
    public func loadStance() throws -> StanceDraft? {
        try database.pool.read { db in
            guard var draft: StanceDraft = try Self.read(.stance, db) else { return nil }
            let left = try Self.left(of: draft.ids + [draft.issueID].compactMap(\.self), db)
            draft.ids.removeAll { !left.contains($0) }
            if let id = draft.issueID, !left.contains(id) { (draft.issueID, draft.level) = (nil, nil) }
            return draft.ids.isEmpty ? nil : draft
        }
    }

    /// Nil if there isn't one, or if everyone it was for is gone.
    public func loadFollowUp() throws -> FollowUpDraft? {
        try database.pool.read { db in
            guard var draft: FollowUpDraft = try Self.read(.followUp, db) else { return nil }
            let left = try Self.left(of: draft.ids, db)
            draft.ids.removeAll { !left.contains($0) }
            return draft.ids.isEmpty ? nil : draft
        }
    }

    // MARK: Changing

    public func save(_ draft: LogDraft) throws { try write(draft, .log) }
    public func save(_ draft: StanceDraft) throws { try write(draft, .stance) }
    public func save(_ draft: FollowUpDraft) throws { try write(draft, .followUp) }

    public func clear(_ kind: Kind = .log) throws {
        try database.pool.write { try $0.execute(sql: "DELETE FROM draft WHERE kind = ?", arguments: [kind.rawValue]) }
    }

    /// The changes that make the drafts name one record in place of others. Empty if none of them do.
    static func naming(_ kept: String, insteadOf others: Set<String>, _ db: Database) throws -> [RowsChange.Key: RowsChange.Values] {
        func renamed(_ id: String) -> String { others.contains(id) ? kept : id }
        func renamed(_ participant: Participant) -> Participant {
            if case .record(let id) = participant { .record(renamed(id)) } else { participant }
        }
        func renamed(_ ids: [String]) -> [String] {
            var seen: Set<String> = []
            return ids.map(renamed).filter { seen.insert($0).inserted }
        }
        var changes: [RowsChange.Key: RowsChange.Values] = [:]
        func change<Draft: Codable & Equatable>(_ kind: Kind, _ rename: (inout Draft) -> Void) throws {
            guard let draft: Draft = try read(kind, db) else { return }
            var new = draft
            rename(&new)
            if new != draft { changes[RowsChange.Key(.draft, kind.rawValue)] = ["contents": try json(new).databaseValue] }
        }
        try change(.log) { (draft: inout LogDraft) in
            var seen: Set<Participant> = []
            draft.participants = draft.participants.map(renamed).filter { seen.insert($0).inserted }
            draft.followUpFor = Set(draft.followUpFor.map(renamed))
        }
        try change(.stance) { (draft: inout StanceDraft) in
            draft.ids = renamed(draft.ids)
            draft.issueID = draft.issueID.map(renamed)
        }
        try change(.followUp) { (draft: inout FollowUpDraft) in draft.ids = renamed(draft.ids) }
        return changes
    }

    // MARK: Helpers

    private static func read<Draft: Decodable>(_ kind: Kind, _ db: Database) throws -> Draft? {
        guard let json = try String.fetchOne(db, sql: "SELECT contents FROM draft WHERE kind = ?", arguments: [kind.rawValue]) else { return nil }
        return try? JSONDecoder().decode(Draft.self, from: Data(json.utf8))
    }

    private func write(_ draft: some Encodable, _ kind: Kind) throws {
        let json = try Self.json(draft)
        try database.pool.write {
            try $0.execute(sql: "INSERT OR REPLACE INTO draft (kind, contents) VALUES (?, ?)", arguments: [kind.rawValue, json])
        }
    }

    private static func json(_ draft: some Encodable) throws -> String { String(decoding: try JSONEncoder().encode(draft), as: UTF8.self) }

    /// The records that are still there, in the Archive or not.
    private static func left(of ids: [String], _ db: Database) throws -> Set<String> {
        try String.fetchSet(db, sql: "SELECT id FROM record WHERE id IN (SELECT value FROM json_each(?))", arguments: [RecordRepository.json(ids)])
    }
}
