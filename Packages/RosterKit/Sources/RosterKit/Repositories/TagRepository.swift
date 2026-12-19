import GRDB

public struct TagRepository: Sendable {
    private let database: AppDatabase

    public init(_ database: AppDatabase) {
        self.database = database
    }

    /// Every tag in alphabetical order, now and after every change. Ends when Roster locks.
    public func observeTags() -> AsyncThrowingStream<[TagUse], any Error> {
        database.observe(["tag", "recordTag", "record"]) { db in
            try Row.fetchAll(db, sql: """
                SELECT tag.id, tag.name, tag.color, count(record.id) FROM tag
                LEFT JOIN recordTag ON recordTag.tagId = tag.id
                LEFT JOIN record ON record.id = recordTag.recordId AND record.archivedAt IS NULL
                GROUP BY tag.id ORDER BY tag.name COLLATE \(DatabaseCollation.localizedStandardCompare.name)
                """)
                .map { TagUse(tag: Tag(id: $0[0], name: $0[1], color: $0[2]), count: $0[3]) }
        }
    }
}
