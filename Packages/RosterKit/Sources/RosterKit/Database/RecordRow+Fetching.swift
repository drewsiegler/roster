import GRDB

extension RecordRow {
    /// The columns `init(row:)` reads, in order. Reading by position keeps 10,000 rows fast.
    static let columns = """
        record.id, record.kind, record.name, record.sortName, record.category, record.status, record.pronouns, \
        record.email, record.phone, record.website, record.address, record.startsAt, record.endsAt, \
        record.engagementRank, record.archivedAt, record.createdAt, record.updatedAt, \
        record.followUpOn, record.followUpNote
        """
    static let columnCount = 19

    /// Leaves out the tags, the last contact and the stance, which are read for a whole list at once.
    init(row: Row) {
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
        followUpOn = row[17]
        followUpNote = row[18]
        tags = []
    }

    /// Fills in every row's tags, in alphabetical order.
    static func addTags(to rows: inout [RecordRow], _ db: Database) throws {
        guard !rows.isEmpty else { return }
        let tags = Dictionary(uniqueKeysWithValues: try Row
            .fetchAll(db, sql: "SELECT id, name, color FROM tag ORDER BY name COLLATE \(DatabaseCollation.localizedStandardCompare.name)")
            .enumerated().map { ($1[0] as String, (position: $0, tag: Tag(id: $1[0], name: $1[1], color: $1[2]))) })
        guard !tags.isEmpty else { return }

        // For a long list, reading every pair is faster than looking up each record.
        let isLong = rows.count > 500
        let pairs = try Row.fetchCursor(
            db, sql: "SELECT recordId, tagId FROM recordTag" + (isLong ? "" : " WHERE recordId IN (SELECT value FROM json_each(?))"),
            arguments: isLong ? [] : [RecordRepository.json(rows.map(\.id))])
        var byRecord: [String: [(position: Int, tag: Tag)]] = [:]
        while let pair = try pairs.next() {
            if let tag = tags[pair[1]] { byRecord[pair[0], default: []].append(tag) }
        }
        for index in rows.indices {
            guard let found = byRecord[rows[index].id] else { continue }
            rows[index].tags = found.sorted { $0.position < $1.position }.map(\.tag)
        }
    }
}
