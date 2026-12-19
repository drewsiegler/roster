import Foundation
import Testing
@testable import RosterKit

@MainActor
struct TagRepositoryTests {
    private let test: TestDatabase
    private let first: Record
    private let second: Record
    private var tags: TagRepository { test.tags }

    init() throws {
        test = try TestDatabase()
        first = try test.records.create(.person, name: "First")
        second = try test.records.create(.org, name: "Second")
        test.advanceClock()
    }

    private func names(_ record: Record) throws -> [String]? { try test.records.record(id: record.id)?.tags.map(\.name) }
    private func changed(_ record: Record) throws -> Bool { try test.records.record(id: record.id)?.updatedAt != record.updatedAt }

    // MARK: Names

    @Test func tagsIgnoreCaseAndOuterSpaces() throws {
        try tags.add(["Housing"], to: [first.id])
        try tags.add([" housing  "], to: [second.id])
        try tags.add(["Éducation", "éducation"], to: [first.id])
        #expect(try names(first) == ["Éducation", "Housing"])
        #expect(try names(second) == ["Housing"])
        #expect(try test.count("tag") == 2)
    }

    @Test func namesComeApartAtCommas() {
        #expect(Tag.names(in: " Mutual   aid, housing,, Housing ,\n transit") == ["Mutual aid", "housing", "transit"])
        #expect(Tag.names(in: " , ") == [])
    }

    @Test func blankTagsAreRefused() throws {
        #expect(throws: TagError.emptyName) { try tags.add(["  "], to: [first.id]) }
        #expect(throws: TagError.emptyName) { try tags.add([], to: [first.id]) }
        try tags.add(["Housing"], to: [first.id])
        let id = try #require(try test.records.record(id: first.id)?.tags.first?.id)
        #expect(throws: TagError.emptyName) { try tags.rename(id, to: " , ") }
        #expect(try names(first) == ["Housing"])
    }

    // MARK: Adding and removing

    @Test func addingTwiceKeepsOne() throws {
        let change = try tags.add(["Housing"], to: [first.id])
        #expect(change.recordIDs == [first.id])
        #expect(try changed(first))
        let again = try tags.add(["housing"], to: [first.id, second.id])
        // Only the record that didn't have it, so undoing this can't take it from the first one.
        #expect(again.recordIDs == [second.id])
        #expect(try tags.add(["Housing"], to: [first.id, second.id]).isEmpty)
        #expect(try test.count("recordTag") == 2)
    }

    @Test func settingTagsAddsAndRemoves() throws {
        try tags.add(["Housing", "Transit"], to: [first.id])
        let change = try tags.setTags(["transit", "Youth"], of: first.id)
        #expect(try names(first) == ["Transit", "Youth"])
        #expect(try tags.setTags(["Youth", "Transit"], of: first.id).isEmpty)
        let redo = try change.applied(to: test.database)
        #expect(try names(first) == ["Housing", "Transit"])
        // The tag it made is gone again.
        #expect(try test.strings("SELECT name FROM tag ORDER BY name") == ["Housing", "Transit"])
        _ = try redo.applied(to: test.database)
        #expect(try names(first) == ["Transit", "Youth"])
        try tags.setTags([], of: first.id)
        #expect(try names(first) == [])
    }

    @Test func recordsThatAreGoneAreSkipped() throws {
        #expect(try tags.add(["Housing"], to: ["gone", first.id]).recordIDs == [first.id])
        #expect(try tags.setTags(["Housing"], of: "gone").isEmpty)
        #expect(try test.count("tag") == 1)
    }

    @Test func undoingKeepsATagThatIsUsedElsewhere() throws {
        let change = try tags.add(["Housing"], to: [first.id])
        try tags.add(["Housing"], to: [second.id])
        _ = try change.applied(to: test.database)
        #expect(try names(first) == [])
        #expect(try names(second) == ["Housing"])
    }

    // MARK: Renaming and deleting

    @Test func renamingToATakenNameIsRefused() throws {
        try tags.add(["Housing", "Transit"], to: [first.id])
        let id = try #require(try test.records.record(id: first.id)?.tags.first?.id)
        #expect(throws: TagError.nameTaken) { try tags.rename(id, to: " TRANSIT") }
        // The same tag with other capitals is fine.
        let change = try tags.rename(id, to: "HOUSING")
        #expect(try names(first) == ["HOUSING", "Transit"])
        _ = try change.applied(to: test.database)
        #expect(try names(first) == ["Housing", "Transit"])
        #expect(try tags.rename(id, to: "Housing").isEmpty)
        #expect(try tags.rename("gone", to: "Other").isEmpty)
    }

    @Test func deletingATagKeepsItsRecords() throws {
        try tags.add(["Housing"], to: [first.id, second.id])
        let before = try #require(try test.records.record(id: first.id))
        test.advanceClock()
        let change = try tags.delete(try #require(before.tags.first?.id))
        #expect(try test.count("tag") == 0)
        #expect(try test.count("record") == 2)
        // Tidying up tags isn't a change to the records.
        #expect(try test.records.record(id: first.id)?.updatedAt == before.updatedAt)
        #expect(change.recordIDs == [])
        #expect(!change.isEmpty)
        _ = try change.applied(to: test.database)
        #expect(try test.records.record(id: first.id) == before)
        #expect(try names(second) == ["Housing"])
    }

    /// Delete a tag, add one with the same name, then undo the first deletion.
    @Test func undoingADeletionJoinsATagWithTheSameName() throws {
        try tags.add(["Housing"], to: [first.id])
        let change = try tags.delete(try #require(try test.records.record(id: first.id)?.tags.first?.id))
        try tags.add(["housing"], to: [second.id])
        _ = try change.applied(to: test.database)
        #expect(try names(first) == ["housing"])
        #expect(try test.count("tag") == 1)
    }

    @Test(.timeLimit(.minutes(1))) func theSidebarCountsSkipArchivedRecords() async throws {
        try test.execute("INSERT INTO tag (id, name) VALUES ('t1', 'transit'), ('t2', 'Housing')")
        for id in [first.id, second.id] { try test.execute("INSERT INTO recordTag VALUES (?, 't1')", [id]) }
        var uses = tags.observeTags().makeAsyncIterator()
        #expect(try await uses.next() == [TagUse(tag: Tag(id: "t2", name: "Housing"), count: 0), TagUse(tag: Tag(id: "t1", name: "transit"), count: 2)])
        try test.records.archive([first.id])
        #expect(try await uses.next()?.map(\.count) == [0, 1])
    }
}
