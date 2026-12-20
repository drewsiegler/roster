import GRDB

/// When records were last contacted. It's worked out from the log each time and never stored.
enum LastContact {
    private static let types = "('" + InteractionType.allCases.filter(\.isContact).map(\.rawValue).joined(separator: "', '") + "')"

    /// By record ID, for everyone in the log. Reading the log once and matching it up here takes 36 ms for 20,000 entries.
    /// A query that does the same takes 700 ms, because it looks up entries in no particular order.
    static func all(_ db: Database) throws -> [String: String] {
        var dates: [String: String] = [:]
        let entries = try Row.fetchCursor(db, sql: "SELECT id, occurredAt FROM interaction WHERE type IN \(types)")
        while let entry = try entries.next() { dates[entry[0]] = entry[1] as String }
        guard !dates.isEmpty else { return [:] }

        var latest: [String: String] = [:]
        let pairs = try Row.fetchCursor(db, sql: "SELECT interactionId, recordId FROM interactionParticipant")
        while let pair = try pairs.next() {
            guard let date = dates[pair[0] as String] else { continue }
            let id: String = pair[1]
            if latest[id].map({ $0 < date }) ?? true { latest[id] = date }
        }
        return latest
    }

    static func of(_ id: String, _ db: Database) throws -> String? {
        try String.fetchOne(
            db, sql: """
                SELECT max(occurredAt) FROM interactionParticipant JOIN interaction ON interaction.id = interactionId
                WHERE recordId = ? AND type IN \(types)
                """, arguments: [id])
    }
}
