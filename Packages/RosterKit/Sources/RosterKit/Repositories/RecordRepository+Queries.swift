import Foundation
import GRDB

extension RecordRepository {
    public func rows(_ query: RecordQuery) throws -> [RecordRow] {
        try database.pool.read { try Self.fetchRows($0, query) }
    }

    /// The matching rows now, and again after every change. Ends when Roster locks.
    public func observeRows(_ query: RecordQuery) -> AsyncThrowingStream<[RecordRow], any Error> {
        database.observe(tables(for: query)) { try Self.fetchRows($0, query) }
    }

    /// How many are in each column of an issue's Spectrum, now and after every change. Nil is Unknown, and empty columns
    /// are left out.
    public func observeStanceCounts(on issueID: String, today: String) -> AsyncThrowingStream<[StanceLevel?: Int], any Error> {
        let query = RecordQuery(smartList: .spectrum(issueID: issueID, today: today))
        return database.observe(tables(for: query)) { Dictionary(grouping: try Self.fetchRows($0, query), by: \.stance).mapValues(\.count) }
    }

    /// Where a change could change the list.
    private func tables(for query: RecordQuery) -> [String] {
        var tables = ["record", "recordTag", "tag"]
        if !query.searchText.isEmpty { tables += ["searchEntry", "fieldValue", "interaction", "interactionParticipant"] }
        if query.readsLog { tables += ["interaction", "interactionParticipant"] }
        if query.readsFields { tables += ["fieldValue", "fieldDefinition"] }
        if query.readsStances { tables += ["stance"] }
        if case .spectrum = query.smartList { tables += ["link"] }
        return tables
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
        let fields = query.readsFields ? try FieldRepository.fetchFields(db) : []
        // By issue ID, and then by record ID.
        var stances: [String: [String: StanceLevel]] = [:]
        for id in query.issueIDs { stances[id] = try CurrentStance.all(db, on: id) }
        var linked: Set<String> = [], here: [String: StanceLevel] = [:]
        if case .spectrum(let id, let today) = query.smartList {
            linked = try idsLinked(to: id, today: today, db)
            here = stances[id] ?? [:]
        }
        let (sql, arguments) = statement(for: query, lastContact, fields, stances, linked)
        var rows: [RecordRow] = []
        let cursor = try Row.fetchCursor(db, sql: sql, arguments: arguments)
        while let row = try cursor.next() {
            var record = RecordRow(row: row)
            record.lastContactAt = lastContact[record.id]
            record.stance = here[record.id]
            rows.append(record)
        }
        try RecordRow.addTags(to: &rows, db)
        if let id = query.sort.column.issueID, let levels = stances[id] { return sorted(rows, by: levels, ascending: query.sort.ascending) }
        switch query.sort.column.field {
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

    /// From opponents to allies, or the other way. The ones without a stance come last both ways, and ties stay as they were.
    private static func sorted(_ rows: [RecordRow], by levels: [String: StanceLevel], ascending: Bool) -> [RecordRow] {
        let byLevel = Dictionary(grouping: rows) { levels[$0.id] }
        let order = ascending ? StanceLevel.allCases : StanceLevel.allCases.reversed()
        return (order.map(Optional.some) + [nil]).flatMap { byLevel[$0] ?? [] }
    }

    /// - Parameters:
    ///   - lastContact: By record ID. Only needed for lists that depend on it, like the other two.
    ///   - stances: By issue ID, and then by record ID.
    ///   - linked: Who belongs in a Spectrum even without a stance.
    private static func statement(
        for query: RecordQuery, _ lastContact: [String: String], _ fields: [CustomField], _ stances: [String: [String: StanceLevel]],
        _ linked: Set<String>
    ) -> (sql: String, arguments: StatementArguments) {
        var conditions: [String] = []
        var arguments: StatementArguments = [:]
        var tables: [String] = []

        // Nil when the text has no letters or digits, and then everything matches.
        if let pattern = FTS5Pattern(matchingAllPrefixesIn: query.searchText.replacing("\0", with: " ")) {
            // Matches are compared by number, not by ID. With 10,000 records that's a third faster.
            tables.append("hit AS MATERIALIZED (SELECT rowid AS id FROM searchIndex WHERE searchIndex MATCH :pattern)")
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
        for (index, filter) in query.fieldFilters.enumerated() {
            let field = "SELECT recordId FROM fieldValue WHERE fieldId = :field\(index)"
            arguments += ["field\(index)": filter.fieldID]
            switch filter {
            case .isBlank: conditions.append("record.id NOT IN (\(field))")
            case .isNotBlank: conditions.append("record.id IN (\(field))")
            case .isAny(let id, let choices):
                let isMany = fields.first { $0.id == id }?.type == .multiChoice
                let tests = choices.enumerated().map { number, choice in
                    arguments += ["choice\(index)_\(number)": isMany ? json([choice]).dropFirst().dropLast().description : choice]
                    // Looking for the ID is five times faster than reading the JSON.
                    return isMany ? "instr(value, :choice\(index)_\(number))" : "value = :choice\(index)_\(number)"
                }
                conditions.append("record.id IN (\(field) AND (\(tests.isEmpty ? "false" : tests.joined(separator: " OR "))))")
            }
        }
        for (index, filter) in query.stanceFilters.enumerated() {
            let levels = stances[filter.issueID] ?? [:]
            // Whoever is Unknown isn't in there, so then it's easier to say who doesn't fit.
            let ids = levels.filter { filter.levels.contains($0.value) != filter.includesUnknown }.map(\.key)
            conditions.append("record.id \(filter.includesUnknown ? "NOT IN" : "IN") (SELECT value FROM json_each(:stance\(index)))")
            arguments += ["stance\(index)": json(ids)]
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
        case .spectrum(let id, _):
            conditions.append("record.kind IN ('person', 'org') AND record.id IN (SELECT value FROM json_each(:members))")
            arguments += ["members": json(Array(linked.union((stances[id] ?? [:]).keys)))]
        case nil: break
        }
        if query.smartList != nil { conditions.append("record.archivedAt IS NULL") }
        let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        var join = ""
        // A column that's gone can't sort anything, so then it's by name.
        var order = Self.order(query.sort.column.field ?? .name, ascending: query.sort.ascending || query.sort.column.field == nil)
        if let id = query.sort.column.customID, let field = fields.first(where: { $0.id == id }) {
            join = "LEFT JOIN fieldValue AS sorted ON sorted.recordId = record.id AND sorted.fieldId = :sortField"
            arguments += ["sortField": id]
            for (index, choice) in field.choices.enumerated() {
                arguments += ["choice\(index)": field.type == .multiChoice ? json([choice.id]).dropFirst().dropLast().description : choice.id]
            }
            order = Self.order(field, ascending: query.sort.ascending)
        }
        let with = tables.isEmpty ? "" : "WITH " + tables.joined(separator: ", ")
        return ("\(with) SELECT \(RecordRow.columns) FROM record \(join) \(filter) ORDER BY \(order)", arguments)
    }

    private static let collation = "COLLATE \(DatabaseCollation.localizedStandardCompare.name)"
    private static let byName = "ifnull(record.sortName, record.name) \(collation)"

    /// Blank values come last in both directions. Ties are in name order.
    private static func order(_ field: RecordField, ascending: Bool) -> String {
        let direction = ascending ? "ASC" : "DESC"
        let name = byName
        switch field {
        case .name, .lastContact, .touchedAt:
            // The last two are sorted afterward.
            let direction = field == .name ? direction : "ASC"
            return "\(name) \(direction), record.id"
        case .engagement:
            // No level counts as 0, which puts those orgs between the two ladders.
            return "ifnull(record.engagementRank, 0) \(direction), \(name), record.id"
        case .tags:
            let first = "(SELECT min(tag.name COLLATE NOCASE) FROM recordTag JOIN tag ON tag.id = recordTag.tagId WHERE recordTag.recordId = record.id)"
            return "\(first) IS NULL, \(first) \(collation) \(direction), \(name), record.id"
        case .startsAt, .endsAt, .createdAt, .updatedAt, .archivedAt, .followUpOn, .kind:
            let column = "record.\(field.column!)"
            return "\(column) IS NULL, \(column) \(direction), \(name), record.id"
        case .sortName, .pronouns, .category, .status, .email, .phone, .website, .address, .followUpNote:
            let column = "record.\(field.column!)"
            return "\(column) IS NULL, \(column) \(collation) \(direction), \(name), record.id"
        }
    }

    /// The same for one of Drew's columns, which is joined as `sorted`. Blank ones come last both ways here too, but a
    /// checkbox only has ticked and blank, so its ticked ones come first or last.
    private static func order(_ field: CustomField, ascending: Bool) -> String {
        let direction = ascending ? "ASC" : "DESC"
        let key = switch field.type {
        case .text: "sorted.value \(collation)"
        // The rest of it only matters when the first words are the same. With whole paragraphs it takes twice as long.
        case .longText: "substr(sorted.value, 1, 40) \(collation) \(direction), sorted.value \(collation)"
        // Comparing them word by word is slow, because most start the same way.
        case .url: "sorted.value COLLATE NOCASE"
        case .number: "CAST(sorted.value AS REAL)"
        case .date: "sorted.value"
        case .checkbox: "sorted.value IS NULL"
        case .choice:
            "CASE sorted.value \(field.choices.indices.map { "WHEN :choice\($0) THEN \($0)" }.joined(separator: " ")) END"
        case .multiChoice:
            // Their places in Drew's order, like 00010004, so it's by the first one and then by the next.
            field.choices.indices.map { "iif(instr(sorted.value, :choice\($0)), '\(String(format: "%04d", $0))', '')" }.joined(separator: " || ")
        }
        return "sorted.value IS NULL AND \(field.type != .checkbox), \(key) \(direction), \(byName), record.id"
    }
}
