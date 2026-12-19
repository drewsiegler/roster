import GRDB
@testable import RosterKit

extension AppDatabase {
    /// Every row of every table, the search index's own storage included.
    func everything() throws -> [String: [String]] {
        try pool.read { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
            return try Dictionary(uniqueKeysWithValues: tables.map { table in
                (table, try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map(\.description).sorted())
            })
        }
    }
}
