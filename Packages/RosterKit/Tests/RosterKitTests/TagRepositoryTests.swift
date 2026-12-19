import Foundation
import Testing
@testable import RosterKit

@MainActor
struct TagRepositoryTests {
    @Test(.timeLimit(.minutes(1))) func theSidebarCountsSkipArchivedRecords() async throws {
        let test = try TestDatabase()
        let first = try test.records.create(.person, name: "First")
        let second = try test.records.create(.org, name: "Second")
        try test.execute("INSERT INTO tag (id, name) VALUES ('t1', 'transit'), ('t2', 'Housing')")
        for id in [first.id, second.id] { try test.execute("INSERT INTO recordTag VALUES (?, 't1')", [id]) }
        var tags = TagRepository(test.database).observeTags().makeAsyncIterator()
        #expect(try await tags.next() == [TagUse(tag: Tag(id: "t2", name: "Housing"), count: 0), TagUse(tag: Tag(id: "t1", name: "transit"), count: 2)])
        try test.records.archive([first.id])
        #expect(try await tags.next()?.map(\.count) == [0, 1])
    }
}
