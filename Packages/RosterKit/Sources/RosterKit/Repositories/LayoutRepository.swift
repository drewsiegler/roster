import Foundation
import GRDB

/// Saves how lists are arranged. It's in the encrypted database because column names can be private.
public struct LayoutRepository: Sendable {
    private let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    /// - Parameter list: A record kind, "archive" or "tag".
    /// - Returns: Nil if nothing was saved, or if it can't be read anymore.
    public func layout(for list: String) throws -> TableLayout? {
        let json = try database.pool.read { try String.fetchOne($0, sql: "SELECT layout FROM tableLayout WHERE list = ?", arguments: [list]) }
        return json.flatMap { try? JSONDecoder().decode(TableLayout.self, from: Data($0.utf8)) }
    }

    public func save(_ layout: TableLayout, for list: String) throws {
        let json = String(decoding: try JSONEncoder().encode(layout), as: UTF8.self)
        try database.pool.write {
            try $0.execute(sql: "INSERT OR REPLACE INTO tableLayout (list, layout) VALUES (?, ?)", arguments: [list, json])
        }
    }
}
