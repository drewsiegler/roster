import Foundation
import GRDB

extension RecordRepository {
    /// - Parameter followUp: Nil to clear the date and the note.
    @discardableResult
    public func setFollowUp(_ followUp: FollowUp?, for ids: [String]) throws -> FollowUpChange {
        let followUp = try followUp.map { try Self.checked($0) }
        return try database.pool.write { db in try apply(Self.change(to: followUp, for: ids, db), db) }
    }

    /// Moves follow-ups to another day. Their notes stay.
    @discardableResult
    public func moveFollowUp(to day: String, for ids: [String]) throws -> FollowUpChange {
        guard Timestamp.isDay(day) else { throw RecordError.invalidValue }
        return try database.pool.write { db in
            try apply(FollowUpChange(steps: Self.followUps(of: ids, db).mapValues { .init(from: $0, to: .init(on: day, note: $0.note)) }), db)
        }
    }

    /// Runs a change that another call gave back.
    func apply(_ change: FollowUpChange) throws -> FollowUpChange {
        try database.pool.write { try apply(change, $0) }
    }

    func apply(_ change: FollowUpChange, _ db: Database) throws -> FollowUpChange {
        let now = try Self.followUps(of: Array(change.steps.keys), db)
        // One that changed since is newer than what this would put there.
        let steps = change.steps.filter { id, step in step.from != step.to && now[id] == step.from }
        for (value, steps) in Dictionary(grouping: steps, by: \.value.to) {
            try db.execute(
                sql: "UPDATE record SET followUpOn = ?, followUpNote = ?, updatedAt = ? WHERE id IN (SELECT value FROM json_each(?))",
                arguments: [value.on, value.note, timestamp, Self.json(steps.map(\.key))])
        }
        return FollowUpChange(steps: steps.mapValues { .init(from: $0.to, to: $0.from) })
    }

    static func change(to followUp: FollowUp?, for ids: [String], _ db: Database) throws -> FollowUpChange {
        let new = FollowUpChange.Value(on: followUp?.on, note: followUp?.note)
        return FollowUpChange(steps: try followUps(of: ids, db).mapValues { .init(from: $0, to: new) })
    }

    static func checked(_ followUp: FollowUp) throws -> FollowUp {
        guard Timestamp.isDay(followUp.on) else { throw RecordError.invalidValue }
        return FollowUp(on: followUp.on, note: cleaned(followUp.note))
    }

    /// Records that are gone are left out.
    static func followUps(of ids: [String], _ db: Database) throws -> [String: FollowUpChange.Value] {
        let sql = "SELECT id, followUpOn, followUpNote FROM record WHERE id IN (SELECT value FROM json_each(?))"
        return Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: sql, arguments: [json(ids)]).map { ($0[0], .init(on: $0[1], note: $0[2])) })
    }
}
