import GRDB

/// A record as a link or a search result shows it.
public struct RecordMatch: Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: RecordKind
    public var name: String
    /// Tells apart records with the same name: the email, or else the category, the tags or the phone
    /// number.
    public var detail: String?
    public var isArchived: Bool

    static let columnCount = 5

    /// - Parameter table: What the query calls the `record` table.
    static func columns(of table: String) -> String {
        """
        \(table).id, \(table).kind, \(table).name, coalesce(\(table).email, \(table).category, (
          SELECT group_concat(tag.name, ', ' ORDER BY tag.name COLLATE \(DatabaseCollation.localizedStandardCompare.name))
          FROM recordTag JOIN tag ON tag.id = recordTag.tagId WHERE recordTag.recordId = \(table).id
        ), \(table).phone), \(table).archivedAt IS NOT NULL
        """
    }

    /// - Parameter index: Where its columns start.
    init(row: Row, startingAt index: Int = 0) {
        id = row[index]
        kind = row[index + 1]
        name = row[index + 2]
        detail = row[index + 3]
        isArchived = row[index + 4]
    }
}
