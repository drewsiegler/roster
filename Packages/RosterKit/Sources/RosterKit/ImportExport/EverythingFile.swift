import Foundation
import GRDB

/// Everything in the database as JSON, for Drew to keep or take elsewhere. Like every export, it isn't encrypted.
enum EverythingFile {
    /// What isn't saved yet, how lists look, and the search tables, which are made from the records.
    static let leftOut: Set<String> = ["draft", "tableLayout", "searchEntry", "grdb_migrations"]

    static func data(_ db: Database, exportedAt: Date) throws -> Data {
        let virtual = try String.fetchAll(db, sql: "SELECT name FROM sqlite_schema WHERE type = 'table' AND sql LIKE 'CREATE VIRTUAL TABLE%'")
        let names = try String.fetchAll(db, sql: "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%'").filter { name in
            !leftOut.contains(name) && !virtual.contains { name == $0 || name.hasPrefix($0 + "_") }
        }
        var tables: [String: [[String: Any]]] = [:]
        for name in names {
            var rows: [[String: Any]] = []
            let cursor = try Row.fetchCursor(db, sql: "SELECT * FROM \(name.quotedDatabaseIdentifier) ORDER BY rowid")
            while let row = try cursor.next() {
                var object: [String: Any] = [:]
                for (column, value) in row { object[column] = json(value) }
                rows.append(object)
            }
            tables[name] = rows
        }
        let file: [String: Any] = ["app": "Roster", "format": 1, "exportedAt": Timestamp.string(from: exportedAt), "tables": tables]
        return try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private static func json(_ value: DatabaseValue) -> Any {
        switch value.storage {
        case .null: NSNull()
        case .int64(let number): NSNumber(value: number)
        case .double(let number): number.isFinite ? NSNumber(value: number) : NSNull()
        case .string(let text): text
        case .blob(let data): data.base64EncodedString()
        }
    }
}
