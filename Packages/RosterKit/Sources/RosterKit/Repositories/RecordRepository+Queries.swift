import GRDB

extension RecordRepository {
    public func rows(_ query: RecordQuery) throws -> [RecordRow] {
        try database.pool.read { try Self.fetchRows($0, query) }
    }

    /// The matching rows now, and again after every change. Ends when Roster locks.
    public func observeRows(_ query: RecordQuery) -> AsyncThrowingStream<[RecordRow], any Error> {
        var tables = ["record", "recordTag", "tag"]
        if !query.searchText.isEmpty { tables += ["searchEntry", "fieldValue", "interaction", "interactionParticipant"] }
        if query.readsLog { tables += ["interaction", "interactionParticipant"] }
        return database.observe(tables) { try Self.fetchRows($0, query) }
    }

    /// Nil if the record is gone.
    public func observeRecord(id: String) -> AsyncThrowingStream<Record?, any Error> {
        database.observe(["record", "recordTag", "tag", "interaction", "interactionParticipant"]) { try Self.fetchRecord($0, id: id) }
    }

    /// How many records of each kind aren't archived. Kinds with none are left out.
    public func observeCounts() -> AsyncThrowingStream<[RecordKind: Int], any Error> {
        database.observe(["record"]) { db in
            let rows = try Row.fetchAll(db, sql: "SELECT kind, count(*) FROM record WHERE archivedAt IS NULL GROUP BY kind")
            return Dictionary(uniqueKeysWithValues: rows.map { ($0[0], $0[1]) })
        }
    }

    /// How many follow-ups are from before today. The Archive doesn't count.
    public func observeOverdueCount(today: String) -> AsyncThrowingStream<Int, any Error> {
        database.observe(["record"]) {
            try Int.fetchOne($0, sql: "SELECT count(*) FROM record WHERE followUpOn < ? AND archivedAt IS NULL", arguments: [today]) ?? 0
        }
    }

    private static func fetchRows(_ db: Database, _ query: RecordQuery) throws -> [RecordRow] {
        let lastContact = query.readsLog ? try LastContact.all(db) : [:]
        let (sql, arguments) = statement(for: query, lastContact)
        var rows: [RecordRow] = []
        let cursor = try Row.fetchCursor(db, sql: sql, arguments: arguments)
        while let row = try cursor.next() {
            var record = RecordRow(row: row)
            record.lastContactAt = lastContact[record.id]
            rows.append(record)
        }
        try RecordRow.addTags(to: &rows, db)
        switch query.sort.field {
        // Someone who was never contacted counts as the longest ago.
        case .lastContact: return sorted(rows, by: { $0.lastContactAt ?? "" }, ascending: query.sort.ascending)
        case .touchedAt: return sorted(rows, by: \.touchedAt, ascending: query.sort.ascending)
        default: return rows
        }
    }

    /// Ties stay in the order they were in.
    private static func sorted(_ rows: [RecordRow], by date: (RecordRow) -> String, ascending: Bool) -> [RecordRow] {
        let dates = rows.map(date)
        return rows.indices.sorted { a, b in
            if dates[a] == dates[b] { return a < b }
            return (dates[a] < dates[b]) == ascending
        }.map { rows[$0] }
    }

    /// - Parameter lastContact: By record ID. Only needed for lists that depend on it.
    private static func statement(for query: RecordQuery, _ lastContact: [String: String]) -> (sql: String, arguments: StatementArguments) {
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
        if let filter = query.engagement {
            let isStronger = switch filter {
            case .atLeast: ">="
            case .opposedAtLeast: "<="
            }
            conditions.append("record.engagementRank \(isStronger) :rank")
            arguments += ["rank": filter.rank]
        }
        if let day = query.overdueOn {
            conditions.append("record.followUpOn < :overdue")
            arguments += ["overdue": day]
        }
        func contacted(since date: String) -> String { json(lastContact.filter { $0.value >= date }.map(\.key)) }
        switch query.smartList {
        case .followUps(let today):
            conditions.append("record.followUpOn <= :due")
            arguments += ["due": Timestamp.day(7, after: today)]
        case .goingCold(let rank, let since):
            conditions.append("record.kind = 'person' AND record.engagementRank >= :coldRank AND record.id NOT IN (SELECT value FROM json_each(:contacted))")
            arguments += ["coldRank": rank, "contacted": contacted(since: since)]
        case .recent(let since):
            conditions.append("(record.updatedAt >= :since OR record.id IN (SELECT value FROM json_each(:contacted)))")
            arguments += ["since": since, "contacted": contacted(since: since)]
        case nil: break
        }
        if query.smartList != nil { conditions.append("record.archivedAt IS NULL") }
        let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        return ("\(search)SELECT \(RecordRow.columns) FROM record \(filter) ORDER BY \(order(query.sort))", arguments)
    }

    /// Blank values come last in both directions. Ties are in name order.
    private static func order(_ sort: RecordSort) -> String {
        let collation = "COLLATE \(DatabaseCollation.localizedStandardCompare.name)"
        let direction = sort.ascending ? "ASC" : "DESC"
        let name = "ifnull(record.sortName, record.name) \(collation)"
        switch sort.field {
        case .name, .lastContact, .touchedAt:
            // The last two are sorted afterward.
            let direction = sort.field == .name ? direction : "ASC"
            return "\(name) \(direction), record.id"
        case .engagement:
            // No level counts as 0, which puts those orgs between the two ladders.
            return "ifnull(record.engagementRank, 0) \(direction), \(name), record.id"
        case .tags:
            let first = "(SELECT min(tag.name COLLATE NOCASE) FROM recordTag JOIN tag ON tag.id = recordTag.tagId WHERE recordTag.recordId = record.id)"
            return "\(first) IS NULL, \(first) \(collation) \(direction), \(name), record.id"
        case .startsAt, .endsAt, .createdAt, .updatedAt, .archivedAt, .followUpOn, .kind:
            let column = "record.\(sort.field.column!)"
            return "\(column) IS NULL, \(column) \(direction), \(name), record.id"
        case .sortName, .pronouns, .category, .status, .email, .phone, .website, .address, .followUpNote:
            let column = "record.\(sort.field.column!)"
            return "\(column) IS NULL, \(column) \(collation) \(direction), \(name), record.id"
        }
    }
}
