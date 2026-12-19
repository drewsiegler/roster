import GRDB

extension RecordRow {
    /// The columns `init(row:tags:)` reads, in order. Reading by position keeps 10,000 rows fast.
    static let columns = """
        record.id, record.kind, record.name, record.sortName, record.category, record.status, record.pronouns, \
        record.email, record.phone, record.website, record.address, record.startsAt, record.endsAt, \
        record.engagementRank, record.archivedAt, record.createdAt, record.updatedAt, \
        (SELECT group_concat(tagId) FROM recordTag WHERE recordId = record.id)
        """
    static let columnCount = 18

    init(row: Row, tags: TagLookup) {
        id = row[0]
        kind = row[1]
        name = row[2]
        sortName = row[3]
        category = row[4]
        status = row[5]
        pronouns = row[6]
        email = row[7]
        phone = row[8]
        website = row[9]
        address = row[10]
        startsAt = row[11]
        endsAt = row[12]
        engagementRank = row[13]
        archivedAt = row[14]
        createdAt = row[15]
        updatedAt = row[16]
        self.tags = tags.tags(row[17])
    }
}

/// Every tag by ID, so a list of rows doesn't need one query per row.
struct TagLookup {
    private var order: [String: (position: Int, tag: Tag)] = [:]

    init(_ db: Database) throws {
        let sql = "SELECT id, name, color FROM tag ORDER BY name COLLATE \(DatabaseCollation.localizedStandardCompare.name)"
        let rows = try Row.fetchCursor(db, sql: sql)
        while let row = try rows.next() {
            order[row[0]] = (order.count, Tag(id: row[0], name: row[1], color: row[2]))
        }
    }

    /// - Parameter ids: Tag IDs joined with commas, as `group_concat` returns them.
    func tags(_ ids: String?) -> [Tag] {
        guard let ids else { return [] }
        return ids.split(separator: ",").compactMap { order[String($0)] }
            .sorted { $0.position < $1.position }
            .map(\.tag)
    }
}
