import Foundation
import GRDB

/// Keeps a half-written log entry while Roster is locked. It's in the encrypted database like everything else.
public struct DraftRepository: Sendable {
    private static let kind = "log"
    private let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    /// Nil if there isn't one, or if it can't be read any more. Anyone who is gone is left out, and a draft that was
    /// editing an entry that's gone becomes a new entry.
    public func load() throws -> LogDraft? {
        try database.pool.read { db in
            guard let json = try String.fetchOne(db, sql: "SELECT contents FROM draft WHERE kind = ?", arguments: [Self.kind]),
                  var draft = try? JSONDecoder().decode(LogDraft.self, from: Data(json.utf8)) else { return nil }
            let ids = draft.participants.compactMap { if case .record(let id) = $0 { id } else { nil } }
            let sql = "SELECT id FROM record WHERE id IN (SELECT value FROM json_each(?))"
            let left = try String.fetchSet(db, sql: sql, arguments: [RecordRepository.json(ids)])
            draft.participants.removeAll { if case .record(let id) = $0 { !left.contains(id) } else { false } }
            draft.followUpFor.formIntersection(draft.participants)
            if let id = draft.editing, try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM interaction WHERE id = ?)", arguments: [id]) != true {
                draft.editing = nil
            }
            return draft
        }
    }

    public func save(_ draft: LogDraft) throws {
        let json = String(decoding: try JSONEncoder().encode(draft), as: UTF8.self)
        try database.pool.write {
            try $0.execute(sql: "INSERT OR REPLACE INTO draft (kind, contents) VALUES (?, ?)", arguments: [Self.kind, json])
        }
    }

    /// The change that makes the draft name one record in place of others. Nil if it doesn't name any of them.
    static func naming(_ kept: String, insteadOf others: Set<String>, _ db: Database) throws -> (key: RowsChange.Key, values: RowsChange.Values)? {
        func renamed(_ participant: Participant) -> Participant {
            if case .record(let id) = participant, others.contains(id) { .record(kept) } else { participant }
        }
        guard let json = try String.fetchOne(db, sql: "SELECT contents FROM draft WHERE kind = ?", arguments: [kind]),
              var draft = try? JSONDecoder().decode(LogDraft.self, from: Data(json.utf8)),
              draft.participants.contains(where: { renamed($0) != $0 }) else { return nil }
        var seen: Set<Participant> = []
        draft.participants = draft.participants.map(renamed).filter { seen.insert($0).inserted }
        draft.followUpFor = Set(draft.followUpFor.map(renamed))
        let contents = String(decoding: try JSONEncoder().encode(draft), as: UTF8.self)
        return (RowsChange.Key(.draft, kind), ["contents": contents.databaseValue])
    }

    public func clear() throws {
        try database.pool.write { try $0.execute(sql: "DELETE FROM draft WHERE kind = ?", arguments: [Self.kind]) }
    }
}
