import GRDB

extension RecordRepository {
    public func rows(_ query: RecordQuery) throws -> [RecordRow] {
        try database.pool.read { try Self.fetchRows($0, query) }
    }

    /// The matching rows now, and again after every change. Ends when Roster locks.
    public func observeRows(_ query: RecordQuery) -> AsyncThrowingStream<[RecordRow], any Error> {
        var tables = ["record", "recordTag", "tag"]
        if !query.searchText.isEmpty { tables += ["searchEntry", "fieldValue", "interaction", "interactionParticipant"] }
        return database.observe(tables) { try Self.fetchRows($0, query) }
    }

    /// Nil if the record is gone.
    public func observeRecord(id: String) -> AsyncThrowingStream<Record?, any Error> {
        database.observe(["record", "recordTag", "tag"]) { try Self.fetchRecord($0, id: id) }
    }

    /// How many records of each kind aren't archived. Kinds with none are left out.
    public func observeCounts() -> AsyncThrowingStream<[RecordKind: Int], any Error> {
        database.observe(["record"]) { db in
            let rows = try Row.fetchAll(db, sql: "SELECT kind, count(*) FROM record WHERE archivedAt IS NULL GROUP BY kind")
            return Dictionary(uniqueKeysWithValues: rows.map { ($0[0], $0[1]) })
        }
    }

    private static func fetchRows(_ db: Database, _ query: RecordQuery) throws -> [RecordRow] {
        let (sql, arguments) = statement(for: query)
        var rows: [RecordRow] = []
        let cursor = try Row.fetchCursor(db, sql: sql, arguments: arguments)
        while let row = try cursor.next() { rows.append(RecordRow(row: row)) }
        try RecordRow.addTags(to: &rows, db)
        return rows
    }

    private static func statement(for query: RecordQuery) -> (sql: String, arguments: StatementArguments) {
        var conditions: [String] = []
        var arguments: StatementArguments = [:]
        var search = ""

        // Nil when the text has no letters or digits, and then everything matches.
        if let pattern = FTS5Pattern(matchingAllPrefixesIn: query.searchText.replacing("\0", with: " ")) {
            // Matches are compared by number, not by ID. With 10,000 records that's a third faster.
            search = "WITH hit AS MATERIALIZED (SELECT rowid AS id FROM searchIndex WHERE searchIndex MATCH :pattern) "
            conditions.append("""
                ((SELECT id FROM searchEntry WHERE source = 'record' AND sourceId = record.id) IN (SELECT id FROM hit)
                OR record.id IN (
                  SELECT substr(sourceId, 1, instr(sourceId, '/') - 1) FROM searchEntry
                  WHERE source = 'fieldValue' AND id IN (SELECT id FROM hit))
                OR record.id IN (
                  SELECT recordId FROM interactionParticipant
                  JOIN searchEntry ON source = 'interaction' AND sourceId = interactionId
                  WHERE searchEntry.id IN (SELECT id FROM hit)))
                """)
            arguments += ["pattern": pattern]
        }
        if let kind = query.kind {
            conditions.append("record.kind = :kind")
            arguments += ["kind": kind]
        }
        switch query.scope {
        case .active: conditions.append("record.archivedAt IS NULL")
        case .archivedOnly: conditions.append("record.archivedAt IS NOT NULL")
        case .includingArchived: break
        }
        if let tagID = query.tagID {
            conditions.append("record.id IN (SELECT recordId FROM recordTag WHERE tagId = :tag)")
            arguments += ["tag": tagID]
        }
        if let rank = query.minimumEngagement {
            conditions.append("record.engagementRank >= :rank")
            arguments += ["rank": rank]
        }
        let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        return ("\(search)SELECT \(RecordRow.columns) FROM record \(filter) ORDER BY \(order(query.sort))", arguments)
    }

    /// Blank values come last in both directions. Ties are in name order.
    private static func order(_ sort: RecordSort) -> String {
        let collation = "COLLATE \(DatabaseCollation.localizedStandardCompare.name)"
        let direction = sort.ascending ? "ASC" : "DESC"
        let name = "ifnull(record.sortName, record.name) \(collation)"
        switch sort.field {
        case .name:
            return "\(name) \(direction), record.id"
        case .engagement:
            // No level counts as 0, which puts those orgs between the two ladders.
            return "ifnull(record.engagementRank, 0) \(direction), \(name), record.id"
        case .tags:
            let first = "(SELECT min(tag.name COLLATE NOCASE) FROM recordTag JOIN tag ON tag.id = recordTag.tagId WHERE recordTag.recordId = record.id)"
            return "\(first) IS NULL, \(first) \(collation) \(direction), \(name), record.id"
        case .startsAt, .endsAt, .createdAt, .updatedAt, .archivedAt, .kind:
            let column = "record.\(sort.field.column!)"
            return "\(column) IS NULL, \(column) \(direction), \(name), record.id"
        case .sortName, .pronouns, .category, .status, .email, .phone, .website, .address:
            let column = "record.\(sort.field.column!)"
            return "\(column) IS NULL, \(column) \(collation) \(direction), \(name), record.id"
        }
    }
}
