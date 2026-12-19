import Foundation
import Testing
@testable import RosterKit

struct RecordRepositoryTests {
    private let test: TestDatabase
    private var records: RecordRepository { test.records }

    init() throws {
        test = try TestDatabase()
    }

    private func current(_ record: Record) throws -> Record {
        try #require(try records.record(id: record.id))
    }

    // MARK: Creating and editing

    @Test(arguments: RecordKind.allCases)
    func everyFieldOfEveryKindCanBeSet(kind: RecordKind) throws {
        let record = try records.create(kind, name: "  Sample  ")
        #expect(record.name == "Sample")
        #expect(record.kind == kind)
        #expect(try current(record) == record)

        for field in RecordField.fields(for: kind) {
            let value: String
            switch field.style(for: kind) {
            case .text: value = "New \(field.rawValue)"
            case .date: value = "2026-12-31"
            case .dateTime: value = "2026-12-31T18:30:00.000Z"
            case .choice where field == .status: value = "paused"
            case .choice, .tags, .readOnly: continue
            }
            try records.setText(value, of: field, for: [record.id])
            #expect(try current(record).row[field] == value)
        }
        try records.setNotes("Likes tea.\nTwo lines.", for: record.id)
        #expect(try current(record).notes == "Likes tea.\nTwo lines.")
    }

    @Test func blankNamesAreRefused() throws {
        #expect(throws: RecordError.emptyName) { try records.create(.person, name: " \n") }
        let record = try records.create(.person, name: "Sample")
        for blank in ["", "  ", nil] {
            #expect(throws: RecordError.emptyName) { try records.setText(blank, of: .name, for: [record.id]) }
        }
        #expect(try current(record).name == "Sample")
    }

    @Test func settingAFieldTheKindDoesNotHaveIsRefused() throws {
        let person = try records.create(.person, name: "Sample")
        let org = try records.create(.org, name: "Sample Org")
        #expect(throws: RecordError.fieldDoesNotApply) {
            try records.setText("they/them", of: .pronouns, for: [person.id, org.id])
        }
        #expect(try current(person).pronouns == nil)
        for field in [RecordField.createdAt, .kind, .tags, .engagement] {
            #expect(throws: RecordError.fieldDoesNotApply) { try records.setText("x", of: field, for: [org.id]) }
        }
    }

    @Test func badDatesAndStatusesAreRefused() throws {
        let campaign = try records.create(.campaign, name: "Sample")
        let event = try records.create(.event, name: "Sample")
        for bad in ["tomorrow", "2026-13-01", "2026-02-30", "2026-12-31T18:30:00.000Z"] {
            #expect(throws: RecordError.invalidValue) { try records.setText(bad, of: .startsAt, for: [campaign.id]) }
        }
        #expect(throws: RecordError.invalidValue) { try records.setText("2026-12-31", of: .startsAt, for: [event.id]) }
        #expect(throws: RecordError.invalidValue) { try records.setText("stalled", of: .status, for: [campaign.id]) }
    }

    @Test func clearingAFieldStoresNull() throws {
        let record = try records.create(.person, name: "Sample")
        try records.setText("555-0100", of: .phone, for: [record.id])
        try records.setText("  ", of: .phone, for: [record.id])
        #expect(try current(record).phone == nil)
    }

    /// A pasted address can have several lines, but a table row has one.
    @Test func lineBreaksBecomeSpaces() throws {
        let record = try records.create(.person, name: "Sample\nPerson")
        #expect(record.name == "Sample Person")
        try records.setText("1 Main St\r\n \n Apt 2 \nSpringfield\n", of: .address, for: [record.id])
        #expect(try current(record).address == "1 Main St Apt 2 Springfield")
    }

    @Test func onlyRealChangesMoveUpdatedAt() throws {
        let record = try records.create(.org, name: "Sample")
        var last = record.updatedAt
        func expectMove(_ moves: Bool, _ change: () throws -> Void) throws {
            test.advanceClock()
            try change()
            let updated = try current(record).updatedAt
            #expect((updated > last) == moves)
            last = updated
        }
        try expectMove(true) { try records.setText("a@example.org", of: .email, for: [record.id]) }
        try expectMove(false) { try records.setText("a@example.org", of: .email, for: [record.id]) }
        try expectMove(true) { try records.setNotes("x", for: record.id) }
        try expectMove(false) { try records.setNotes("x", for: record.id) }
        try expectMove(true) { try records.setEngagement(2, for: [record.id]) }
        try expectMove(false) { try records.setEngagement(2, for: [record.id]) }
        try expectMove(true) { try records.archive([record.id]) }
        try expectMove(true) { try records.restore([record.id]) }
        #expect(try current(record).createdAt == record.createdAt)
    }

    // MARK: Engagement

    @Test func orgsUseBothLaddersAndPeopleOnlyOne() throws {
        let person = try records.create(.person, name: "Sample")
        let org = try records.create(.org, name: "Sample Org")
        #expect(try records.engagementLevels(for: .person).map(\.rank) == [1, 2, 3, 4, 5])
        #expect(try records.engagementLevels(for: .org).map(\.rank) == [-5, -4, -3, -2, -1, 1, 2, 3, 4, 5])
        #expect(try records.engagementLevels(for: .event).isEmpty)

        try records.setEngagement(3, for: [person.id, org.id])
        #expect(try current(person).engagementRank == 3)
        try records.setEngagement(-3, for: [org.id])
        #expect(try current(org).engagementRank == -3)
        try records.setEngagement(nil, for: [org.id])
        #expect(try current(org).engagementRank == nil)
    }

    @Test func levelsThatDoNotExistAreRefused() throws {
        let person = try records.create(.person, name: "Sample")
        let org = try records.create(.org, name: "Sample Org")
        let place = try records.create(.place, name: "Sample Place")
        for rank in [0, 6, -1] {
            #expect(throws: RecordError.unknownLevel) { try records.setEngagement(rank, for: [org.id, person.id]) }
        }
        #expect(throws: RecordError.fieldDoesNotApply) { try records.setEngagement(1, for: [place.id]) }
        #expect(try current(org).engagementRank == nil)
    }

    // MARK: Archiving and deleting

    @Test func archivingAndRestoringKeepsEverything() throws {
        let record = try records.create(.person, name: "Sample")
        try records.setNotes("Kept", for: record.id)
        try records.archive([record.id])
        #expect(try current(record).archivedAt != nil)
        #expect(try current(record).notes == "Kept")
        try records.restore([record.id])
        #expect(try current(record).archivedAt == nil)
    }

    @Test func onlyArchivedRecordsCanBeDeletedForever() throws {
        let archived = try records.create(.person, name: "Archived")
        let active = try records.create(.person, name: "Active")
        try records.archive([archived.id])
        #expect(throws: RecordError.notArchived) { try records.deleteForever([archived.id, active.id]) }
        #expect(try test.count("record") == 2)
        try records.deleteForever([archived.id])
        #expect(try records.record(id: archived.id) == nil)
        #expect(try test.count("record") == 1)
    }

    @Test func deletingForeverTakesWhatTheSpecSays() throws {
        let gone = try records.create(.person, name: "Gone")
        let kept = try records.create(.org, name: "Kept")
        let issue = try records.create(.issue, name: "Issue")
        try test.execute("INSERT INTO link (id, fromId, typeId, toId, createdAt) SELECT 'l1', ?, id, ?, '' FROM linkType WHERE name = 'member of'", [gone.id, kept.id])
        try test.execute("INSERT INTO stance (id, recordId, issueId, level, recordedOn, createdAt) VALUES ('s1', ?, ?, 1, '2026-12-01', '')", [gone.id, issue.id])
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'person', 'Skill', 'text')")
        try test.execute("INSERT INTO fieldValue VALUES (?, 'f1', 'Cooking')", [gone.id])
        try test.execute("INSERT INTO tag (id, name) VALUES ('t1', 'Housing')")
        try test.execute("INSERT INTO recordTag VALUES (?, 't1')", [gone.id])
        try test.execute("INSERT INTO wikiLink VALUES ('w1', ?, 'Vault', 'Sample.md', '')", [gone.id])
        try test.addInteraction("Shared call", with: [gone.id, kept.id])
        try test.addInteraction("Only theirs", with: [gone.id])

        #expect(try current(gone).tags == [Tag(id: "t1", name: "Housing")])
        #expect(try records.deletionSummary(for: [gone.id]) == DeletionSummary(
            records: 1, links: 1, stances: 1, customValues: 1, wikiLinks: 1,
            interactions: [.init(summary: "Only theirs", occurredAt: "2026-12-01T00:00:00.000Z")]))
        #expect(try records.deletionSummary(for: [gone.id, kept.id]).interactions.count == 2)
        #expect(try records.deletionSummary(for: [issue.id]).stances == 1)

        try records.archive([gone.id])
        try records.deleteForever([gone.id])
        for table in ["link", "stance", "fieldValue", "recordTag", "wikiLink"] {
            #expect(try test.count(table) == 0, "\(table)")
        }
        #expect(try test.strings("SELECT summary FROM interaction") == ["Shared call"])
        #expect(try test.count("tag") == 1)
        #expect(try test.count("record") == 2)
    }
}
