import Foundation
import Testing
@testable import RosterKit

/// Undo: every change gives back the change that reverses it.
struct RecordChangeTests {
    private let test: TestDatabase
    private var records: RecordRepository { test.records }

    init() throws {
        test = try TestDatabase()
    }

    private func current(_ record: Record) throws -> Record {
        try #require(try records.record(id: record.id))
    }

    @Test func undoingPutsBackEachRecordsOwnValue() throws {
        let first = try records.create(.person, name: "First")
        let second = try records.create(.person, name: "Second")
        let third = try records.create(.person, name: "Third")
        try records.setText("555-0100", of: .phone, for: [first.id])
        try records.setText("555-0199", of: .phone, for: [third.id])

        let undo = try records.setText("555-0199", of: .phone, for: [first.id, second.id, third.id])
        // The third already had that number, so it wasn't changed.
        #expect(undo.recordIDs == [first.id, second.id])
        let redo = try records.apply(undo)
        #expect(try [first, second, third].map { try current($0).phone } == ["555-0100", nil, "555-0199"])
        #expect(try records.apply(redo) == undo)
        #expect(try [first, second, third].map { try current($0).phone } == ["555-0199", "555-0199", "555-0199"])
    }

    @Test func engagementAndArchivingCanBeUndone() throws {
        let org = try records.create(.org, name: "Sample Org")
        try records.setEngagement(2, for: [org.id])
        let engagement = try records.setEngagement(-3, for: [org.id])
        try records.apply(engagement)
        #expect(try current(org).engagementRank == 2)

        let archiving = try records.archive([org.id])
        let archivedAt = try current(org).archivedAt
        test.advanceClock()
        let restoring = try records.apply(archiving)
        #expect(try current(org).archivedAt == nil)
        test.advanceClock()
        try records.apply(restoring)
        #expect(try current(org).archivedAt == archivedAt)
        test.advanceClock()
        // It was archived already, so there's nothing to undo.
        #expect(try records.archive([org.id]).isEmpty)
        #expect(try current(org).archivedAt == archivedAt)
    }

    @Test func changingNothingGivesNothingToUndo() throws {
        let record = try records.create(.person, name: "Sample")
        #expect(try records.setText(" Sample ", of: .name, for: [record.id]).isEmpty)
        #expect(try records.setText("", of: .email, for: [record.id]).isEmpty)
        #expect(try !records.setText("a@example.org", of: .email, for: [record.id]).isEmpty)
    }

    @Test func undoingSkipsRecordsThatAreGone() throws {
        let record = try records.create(.person, name: "Sample")
        let undo = try records.setText("Other", of: .name, for: [record.id])
        try records.archive([record.id])
        try records.deleteForever([record.id])
        #expect(try records.apply(undo).isEmpty)
    }

    // MARK: Taking back a new record

    @Test func anUntouchedNewRecordCanBeRemoved() throws {
        let record = try records.create(.person, name: "New Person")
        #expect(try records.removeUntouched(record))
        #expect(try records.record(id: record.id) == nil)
        #expect(try !records.removeUntouched(record))
    }

    /// Deleting anything with data in it has to go through the Archive.
    @Test func aRecordWithAnythingInItIsKept() throws {
        let other = try records.create(.org, name: "Other")
        let issue = try records.create(.issue, name: "Issue")
        func expectKept(_ label: String, _ change: (Record) throws -> Void) throws {
            let record = try records.create(.person, name: "New Person")
            try change(record)
            #expect(try !records.removeUntouched(record), "\(label)")
            #expect(try records.record(id: record.id) != nil, "\(label)")
        }
        // The clock doesn't move between these, so the timestamps alone can't tell.
        try expectKept("name") { try records.setText("Sample", of: .name, for: [$0.id]) }
        try expectKept("field") { try records.setText("555-0100", of: .phone, for: [$0.id]) }
        try expectKept("notes") { try records.setNotes("x", for: $0.id) }
        try expectKept("engagement") { try records.setEngagement(1, for: [$0.id]) }
        try expectKept("archived") { try records.archive([$0.id]) }
        try expectKept("cleared again") {
            test.advanceClock()
            try records.setNotes("x", for: $0.id)
            try records.setNotes("", for: $0.id)
        }
        try test.execute("INSERT INTO tag (id, name) VALUES ('t1', 'Housing')")
        try expectKept("tag") { try test.execute("INSERT INTO recordTag VALUES (?, 't1')", [$0.id]) }
        try expectKept("link from") {
            try test.execute("INSERT INTO link (id, fromId, typeId, toId, createdAt) SELECT 'l1', ?, id, ?, '' FROM linkType WHERE name = 'member of'", [$0.id, other.id])
        }
        try expectKept("link to") {
            try test.execute("INSERT INTO link (id, fromId, typeId, toId, createdAt) SELECT 'l2', ?, id, ?, '' FROM linkType WHERE name = 'member of'", [other.id, $0.id])
        }
        try expectKept("stance") {
            try test.execute("INSERT INTO stance (id, recordId, issueId, level, recordedOn, createdAt) VALUES ('s1', ?, ?, 1, '2026-12-01', '')", [$0.id, issue.id])
        }
        try expectKept("interaction") { try test.addInteraction("Call", with: [$0.id]) }
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'person', 'Skill', 'text')")
        try expectKept("custom field") { try test.execute("INSERT INTO fieldValue VALUES (?, 'f1', 'Cooking')", [$0.id]) }
        try expectKept("wiki link") { try test.execute("INSERT INTO wikiLink VALUES ('w1', ?, 'Vault', 'Sample.md', '')", [$0.id]) }
    }
}
