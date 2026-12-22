import Foundation
import GRDB

/// Reads what a merge needs, and works out what it changes.
struct MergeWork {
    let merge: Merge
    /// In the order of `Merge.ids`.
    let records: [Record]
    /// Drew's columns for this kind of record.
    let fields: [CustomField]
    /// What's in them, by record and then by column.
    let values: [String: [String: String]]
    private let levels: [EngagementLevel]

    private var kept: Record { records.first { $0.id == merge.kept }! }
    private var others: [Record] { records.filter { $0.id != merge.kept } }
    /// The kept record first.
    private var inOrder: [Record] { [kept] + others }
    private var otherIDs: Set<String> { Set(others.map(\.id)) }

    init(_ merge: Merge, _ db: Database) throws {
        var merge = merge, seen: Set<String> = []
        merge.ids.removeAll { !seen.insert($0).inserted }
        guard merge.ids.count > 1 else { throw MergeError.needsTwo }
        guard merge.ids.count <= Merge.limit else { throw MergeError.tooMany }
        let records = try merge.ids.compactMap { try RecordRepository.fetchRecord(db, id: $0) }
        guard records.count == merge.ids.count, seen.contains(merge.kept) else { throw MergeError.gone }
        guard records.allSatisfy({ $0.archivedAt == nil }) else { throw MergeError.archived }
        guard Set(records.map(\.kind)).count == 1 else { throw MergeError.differentKinds }
        self.merge = merge
        self.records = records
        fields = try FieldRepository.fetchFields(db).filter { $0.kind == records[0].kind }

        var values: [String: [String: String]] = [:]
        let sql = "SELECT recordId, fieldId, value FROM fieldValue WHERE recordId IN (SELECT value FROM json_each(?))"
        for row in try Row.fetchAll(db, sql: sql, arguments: [RecordRepository.json(merge.ids)]) {
            values[row[0], default: [:]][row[1]] = row[2] as String
        }
        self.values = values
        levels = try LadderRepository.fetchLevels(db).filter { $0.kind == records[0].kind }
    }

    // MARK: Choosing

    var suggested: Merge {
        func filledIn(_ record: Record) -> Int {
            columns.filter { self[$0, record] != nil }.count + (record.notes.isEmpty ? 0 : 1) + record.tags.count
        }
        let best = records.max { (filledIn($0), $1.createdAt, $1.id) < (filledIn($1), $0.createdAt, $0.id) }!
        return Merge(ids: merge.ids, kept: best.id)
    }

    func preview(_ db: Database) throws -> MergePreview {
        let links = try LinkRepository.links(ofAny: merge.ids, db), between = links.filter { merge.ids.contains($0.fromID) && merge.ids.contains($0.toID) }
        let entries = try participations(db), own = Set(entries.filter { $0.recordID == merge.kept }.map(\.entryID))
        return MergePreview(
            records: records,
            conflicts: columns.compactMap { column in
                let values = values(in: column)
                return isConflict(values, column) ? Merge.Conflict(column: column, values: values) : nil
            },
            links: links.filter { (otherIDs.contains($0.fromID) || otherIDs.contains($0.toID)) && !between.contains($0) }.count,
            entries: Set(entries.map(\.entryID)).subtracting(own).count,
            stances: try stances(db).filter { otherIDs.contains($0.recordID) || otherIDs.contains($0.issueID) }.count,
            tags: newTags.count, linksBetween: between.count)
    }

    // MARK: What each record has

    /// The columns that hold one value, in the order of the detail column. The follow-up's date stands for its note too.
    private var columns: [ColumnID] {
        let others: Set<RecordField> = [.tags, .lastContact, .followUpNote, .createdAt, .updatedAt]
        return RecordField.fields(for: kept.kind).filter { !others.contains($0) }.map(ColumnID.field)
            + fields.filter { $0.type != .multiChoice && $0.type != .checkbox }.map { .custom($0.id) }
    }

    private subscript(column: ColumnID, record: Record) -> String? {
        switch column {
        case .field(.engagement): record.engagementRank.map(String.init)
        case .field(.followUpOn):
            record.followUpOn == nil && record.followUpNote == nil
                ? nil : [record.followUpOn, record.followUpNote].compactMap(\.self).joined(separator: " ")
        case .field(let field): record.row[field]
        case .custom(let id): values[record.id]?[id]
        case .stance: nil
        }
    }

    private func values(in column: ColumnID) -> [String: String] {
        Dictionary(uniqueKeysWithValues: records.compactMap { record in self[column, record].map { (record.id, $0) } })
    }

    private func isConflict(_ values: [String: String], _ column: ColumnID) -> Bool {
        Set(values.values.map { SameValue.key($0, of: column.field) }).count > 1
    }

    /// The record a column comes from. Nil if it's blank on all of them.
    private func source(of column: ColumnID) -> Record? {
        let chosen = merge.choices[column].flatMap { id in records.first { $0.id == id } }
        return ([chosen].compactMap(\.self) + inOrder).first { self[column, $0] != nil }
    }

    private var newTags: [Tag] {
        var seen = Set(kept.tags.map(\.id))
        return others.flatMap(\.tags).filter { seen.insert($0.id).inserted }
    }

    // MARK: What changes

    func change(at date: Date, _ db: Database) throws -> RowsChange {
        let timestamp = Timestamp.string(from: date).databaseValue
        var change = RowsChange()
        for other in others { change.editing[.init(.record, other.id)] = ["archivedAt": timestamp, "updatedAt": timestamp] }
        var record = keptFields()
        record["notes"] = notes()?.databaseValue
        record["createdAt"] = records.map(\.createdAt).min()!.databaseValue
        record["updatedAt"] = timestamp
        change.editing[.init(.record, kept.id)] = record

        for tag in newTags {
            change.adding[.init(.recordTag, kept.id, tag.id)] = ["recordId": kept.id.databaseValue, "tagId": tag.id.databaseValue]
        }
        changeValues(&change)
        changeLinks(try LinkRepository.links(ofAny: merge.ids, db), on: Timestamp.day(from: date), try symmetricTypes(db), &change)
        changeEntries(try participations(db), &change)
        changeStances(try stances(db), &change)
        try changeWikiLinks(db, &change)
        try changeKeptApart(db, &change)
        if let draft = try DraftRepository.naming(kept.id, insteadOf: otherIDs, db) { change.editing[draft.key] = draft.values }
        return change
    }

    private func keptFields() -> RowsChange.Values {
        var changed: RowsChange.Values = [:]
        for column in columns {
            guard case .field(let field) = column, let source = source(of: column), source.id != kept.id else { continue }
            switch field {
            case .engagement: changed["engagementRank"] = source.engagementRank.databaseValue
            case .followUpOn:
                changed["followUpOn"] = source.followUpOn.databaseValue
                changed["followUpNote"] = source.followUpNote.databaseValue
            default: changed[field.column!] = source.row[field].databaseValue
            }
        }
        // They can come from different records, and then the end goes with the start.
        if let start = source(of: .field(.startsAt)), let startsAt = start.startsAt,
           let endsAt = source(of: .field(.endsAt))?.endsAt, endsAt < startsAt {
            changed["endsAt"] = start.endsAt.databaseValue
        }
        return changed
    }

    /// Nil if there's nothing to add to the kept record's notes.
    private func notes() -> String? {
        let own = OtherContactInfo(notes: kept.notes)
        var all = own
        var texts = [own.text]
        for other in others.map({ OtherContactInfo(notes: $0.notes) }) {
            if !other.text.isEmpty, !texts.contains(where: { $0.contains(other.text) }) { texts.append(other.text) }
            all.add(names: other.names, lines: other.lines)
        }
        let replaced = replaced()
        if !replaced.isEmpty { texts.append((["Replaced in a merge"] + replaced).joined(separator: "\n")) }
        all.text = texts.filter { !$0.isEmpty }.joined(separator: "\n\n")
        all.add(names: inOrder.map(\.name), lines: OtherContactInfo.fields.filter { columns.contains(.field($0)) }.flatMap { field in
            inOrder.compactMap { record in record.row[field].map { .init(field: field, value: $0) } }
        })
        // What the record itself says now doesn't need to be there.
        let name = source(of: .field(.name))!.name
        all.names.removeAll { $0.readsAs == name.readsAs }
        for field in OtherContactInfo.fields where columns.contains(.field(field)) {
            guard let value = source(of: .field(field))?.row[field] else { continue }
            all.lines.removeAll { $0.isSame(as: .init(field: field, value: value)) }
        }
        return all == own ? nil : all.notes
    }

    /// What the kept record says now and won't after this, like "Pronouns: she/her". The others are in the Archive as they
    /// were, but this record isn't. Its name and contact info have their own places in the notes.
    private func replaced() -> [String] {
        let changed = keptFields(), listed: [RecordField] = [.name] + OtherContactInfo.fields
        return columns.compactMap { column in
            guard let old = self[column, kept] else { return nil }
            // An end can also go because the start does.
            let isReplaced = if column == .field(.endsAt), let end = changed["endsAt"] { end != old.databaseValue }
                else { source(of: column).flatMap { self[column, $0] } != old }
            guard isReplaced else { return nil }
            switch column {
            case .field(let field) where listed.contains(field): return nil
            case .field(.sortName) where DuplicateFinder.tokens(old, isPerson: true) == DuplicateFinder.tokens(kept.name, isPerson: true): return nil
            case .field(.engagement):
                return "\(RecordField.engagement.title): \(levels.first { $0.rank == kept.engagementRank }?.name ?? old)"
            case .field(.followUpOn):
                return "\(RecordField.followUpOn.title): " + [kept.followUpOn.map(Self.shown), kept.followUpNote].compactMap(\.self).joined(separator: ", ")
            case .field(let field):
                return "\(field.title): \([.startsAt, .endsAt].contains(field) ? Self.shown(old) : old)"
            case .custom(let id):
                guard let field = fields.first(where: { $0.id == id }) else { return nil }
                return "\(field.name): \(field.type == .longText ? old : field.text(old))"
            case .stance: return nil
            }
        }
    }

    /// A day or a time, the way the rest of Roster shows it.
    private static func shown(_ stored: String) -> String {
        if let day = Timestamp.date(fromDay: stored) { return day.formatted(date: .abbreviated, time: .omitted) }
        return Timestamp.date(from: stored)?.formatted(date: .abbreviated, time: .shortened) ?? stored
    }

    private func changeValues(_ change: inout RowsChange) {
        for field in fields {
            let value: String? = switch field.type {
            case .multiChoice: field.value(choosing: records.flatMap { field.choiceIDs(in: values[$0.id]?[field.id]) })
            case .checkbox: records.contains { values[$0.id]?[field.id] == "1" } ? "1" : nil
            default: source(of: .custom(field.id)).flatMap { values[$0.id]?[field.id] }
            }
            let key = RowsChange.Key(.fieldValue, kept.id, field.id)
            guard let value, value != values[kept.id]?[field.id] else { continue }
            if values[kept.id]?[field.id] != nil {
                change.editing[key] = ["value": value.databaseValue]
            } else {
                change.adding[key] = ["recordId": kept.id.databaseValue, "fieldId": field.id.databaseValue, "value": value.databaseValue]
            }
        }
    }

    // MARK: Links

    private func symmetricTypes(_ db: Database) throws -> Set<String> {
        try String.fetchSet(db, sql: "SELECT id FROM linkType WHERE symmetric = 1")
    }

    private func changeLinks(_ links: [LinkChange.Link], on today: String, _ symmetric: Set<String>, _ change: inout RowsChange) {
        func isTheKeptOnes(_ link: LinkChange.Link) -> Bool { link.fromID == kept.id || link.toID == kept.id }
        func isCurrent(_ link: LinkChange.Link) -> Bool { link.details.isCurrent && link.details.endedOn.map { $0 >= today } ?? true }
        func readTheSame(_ a: LinkChange.Link, _ b: LinkChange.Link) -> Bool {
            guard a.typeID == b.typeID else { return false }
            let isSameWay = (a.fromID, a.toID) == (b.fromID, b.toID)
            guard isSameWay || (symmetric.contains(a.typeID) && (a.fromID, a.toID) == (b.toID, b.fromID)) else { return false }
            return (isCurrent(a) && isCurrent(b)) || a.details == b.details
        }
        var moved: [LinkChange.Link] = []
        for link in links.filter(isTheKeptOnes) + links.filter({ !isTheKeptOnes($0) }) {
            var new = link
            if otherIDs.contains(link.fromID) { new.fromID = kept.id }
            if otherIDs.contains(link.toID) { new.toID = kept.id }
            if new.fromID == new.toID {
                change.removing.insert(.init(.link, link.id))
            } else if let same = moved.firstIndex(where: { readTheSame($0, new) }) {
                change.removing.insert(.init(.link, link.id))
                moved[same].details.add(new.details)
            } else {
                moved.append(new)
            }
        }
        let before = Dictionary(uniqueKeysWithValues: links.map { ($0.id, $0) })
        for link in moved where link != before[link.id] {
            change.editing[.init(.link, link.id)] = [
                "fromId": link.fromID.databaseValue, "toId": link.toID.databaseValue, "role": link.details.role.databaseValue,
                "startedOn": link.details.startedOn.databaseValue, "endedOn": link.details.endedOn.databaseValue,
                "note": link.details.note.databaseValue,
            ]
        }
    }

    // MARK: The log, stances and wiki notes

    private func participations(_ db: Database) throws -> [(entryID: String, recordID: String)] {
        let sql = "SELECT interactionId, recordId FROM interactionParticipant WHERE recordId IN (SELECT value FROM json_each(?))"
        return try Row.fetchAll(db, sql: sql, arguments: [RecordRepository.json(merge.ids)]).map { ($0[0], $0[1]) }
    }

    private func changeEntries(_ participations: [(entryID: String, recordID: String)], _ change: inout RowsChange) {
        let own = Set(participations.filter { $0.recordID == kept.id }.map(\.entryID))
        for (entryID, recordID) in participations where recordID != kept.id {
            change.removing.insert(.init(.interactionParticipant, entryID, recordID))
            if own.contains(entryID) { continue }
            change.adding[.init(.interactionParticipant, entryID, kept.id)] = [
                "interactionId": entryID.databaseValue, "recordId": kept.id.databaseValue,
            ]
        }
    }

    /// In the order they count in.
    private func stances(_ db: Database) throws -> [StanceChange.Entry] {
        let sql = """
            SELECT id, recordId, issueId, level, note, recordedOn, createdAt FROM stance
            WHERE recordId IN (SELECT value FROM json_each(:ids)) OR issueId IN (SELECT value FROM json_each(:ids))
            ORDER BY recordedOn, createdAt, rowid
            """
        return try Row.fetchAll(db, sql: sql, arguments: ["ids": RecordRepository.json(merge.ids)]).compactMap { row in
            guard let level = StanceLevel(rawValue: row[3]) else { return nil }
            return StanceChange.Entry(id: row[0], recordID: row[1], issueID: row[2], level: level, note: row[4], recordedOn: row[5], createdAt: row[6])
        }
    }

    private func changeStances(_ stances: [StanceChange.Entry], _ change: inout RowsChange) {
        struct Place: Hashable { var recordID: String, issueID: String }
        var last: [Place: StanceChange.Entry] = [:]
        for stance in stances {
            let old = Place(recordID: stance.recordID, issueID: stance.issueID)
            let new = Place(
                recordID: otherIDs.contains(old.recordID) ? kept.id : old.recordID, issueID: otherIDs.contains(old.issueID) ? kept.id : old.issueID)
            // The same thing, written down on both of them.
            if let last = last[new], Place(recordID: last.recordID, issueID: last.issueID) != old,
               (last.level, last.recordedOn, last.note) == (stance.level, stance.recordedOn, stance.note) {
                change.removing.insert(.init(.stance, stance.id))
                continue
            }
            last[new] = stance
            if new != old { change.editing[.init(.stance, stance.id)] = ["recordId": new.recordID.databaseValue, "issueId": new.issueID.databaseValue] }
        }
    }

    private func changeWikiLinks(_ db: Database, _ change: inout RowsChange) throws {
        let sql = """
            SELECT id, recordId, relativePath FROM wikiLink WHERE recordId IN (SELECT value FROM json_each(?)) ORDER BY recordId <> ?, createdAt, id
            """
        // Whatever the vault was called when it was linked, as `WikiRepository` does.
        var seen: Set<WikiNote> = []
        for row in try Row.fetchAll(db, sql: sql, arguments: [RecordRepository.json(merge.ids), kept.id]) {
            let isNew = seen.insert(WikiNote(row[2])).inserted, key = RowsChange.Key(.wikiLink, row[0] as String)
            if row[1] == kept.id { continue }
            if isNew { change.editing[key] = ["recordId": kept.id.databaseValue] } else { change.removing.insert(key) }
        }
    }

    /// Whoever Drew said isn't one of the others isn't the kept one either.
    private func changeKeptApart(_ db: Database, _ change: inout RowsChange) throws {
        let sql = """
            SELECT firstId, secondId FROM notDuplicate
            WHERE firstId IN (SELECT value FROM json_each(:ids)) OR secondId IN (SELECT value FROM json_each(:ids))
            """
        let pairs = try Row.fetchAll(db, sql: sql, arguments: ["ids": RecordRepository.json(merge.ids)]).map { DuplicateFinder.Pair($0[0], $0[1]) }
        for pair in pairs {
            let apart = [pair.first, pair.second].filter { !merge.ids.contains($0) }
            guard let someone = apart.first else { continue }
            let new = DuplicateFinder.Pair(kept.id, someone)
            // One that's there already is left alone, by undo too.
            change.adding[new.key] = new.values
        }
    }
}

private extension LinkDetails {
    /// Fills in the blanks from a link that reads the same. What doesn't fit goes in the note.
    mutating func add(_ other: LinkDetails) {
        var left: [String] = []
        if let role, let more = other.role, more.readsAs != role.readsAs { left.append(more) }
        if let startedOn, let more = other.startedOn, more != startedOn { left.append("from \(more)") }
        if let endedOn, let more = other.endedOn, more != endedOn { left.append("until \(more)") }
        role = role ?? other.role
        startedOn = startedOn ?? other.startedOn
        endedOn = endedOn ?? other.endedOn
        var lines = [note].compactMap(\.self)
        if let more = other.note, note?.contains(more) != true { lines.append(more) }
        if !left.isEmpty { lines.append("Also: " + left.joined(separator: ", ")) }
        note = lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
