import GRDB

/// Works out where everyone stands on an issue: the latest stance by its date, and then by when it was added.
///
/// Every list, filter, column and Spectrum asks this, so they always agree. It reads the issue's whole history and
/// matches it up in memory, which is twice as fast as asking the database to.
enum CurrentStance {
    /// - Parameters:
    ///   - day: Leaves out everything after it.
    ///   - ids: Only these records. Nil for all of them.
    /// - Returns: By record ID. Records without a stance aren't in it.
    static func all(_ db: Database, on issueID: String, asOf day: String? = nil, of ids: [String]? = nil) throws -> [String: StanceLevel] {
        var sql = "SELECT recordId, level, recordedOn, createdAt FROM stance WHERE issueId = :issue"
        var arguments: StatementArguments = ["issue": issueID]
        if let day {
            sql += " AND recordedOn <= :day"
            arguments += ["day": day]
        }
        if let ids {
            sql += " AND recordId IN (SELECT value FROM json_each(:ids))"
            arguments += ["ids": RecordRepository.json(ids)]
        }
        var latest: [String: (level: StanceLevel, day: String, createdAt: String)] = [:]
        // In the order they were added, so the later of two that tie wins.
        let rows = try Row.fetchCursor(db, sql: sql + " ORDER BY rowid", arguments: arguments)
        while let row = try rows.next() {
            let id: String = row[0], day: String = row[2], createdAt: String = row[3]
            if let last = latest[id], (last.day, last.createdAt) > (day, createdAt) { continue }
            guard let level = StanceLevel(rawValue: row[1]) else { continue }
            latest[id] = (level, day, createdAt)
        }
        return latest.mapValues(\.level)
    }
}
