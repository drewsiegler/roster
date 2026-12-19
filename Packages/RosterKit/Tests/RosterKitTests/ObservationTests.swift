import Foundation
import Testing
@testable import RosterKit

@MainActor
struct ObservationTests {
    @Test(.timeLimit(.minutes(1))) func rowsRecordsAndCountsUpdateAfterAnEdit() async throws {
        let test = try TestDatabase()
        let record = try test.records.create(.person, name: "Before")
        var rows = test.records.observeRows(RecordQuery(kind: .person)).makeAsyncIterator()
        var detail = test.records.observeRecord(id: record.id).makeAsyncIterator()
        var counts = test.records.observeCounts().makeAsyncIterator()
        #expect(try await rows.next()?.map(\.name) == ["Before"])
        #expect(try await detail.next()??.name == "Before")
        #expect(try await counts.next()?[.person] == 1)

        try test.records.setText("After", of: .name, for: [record.id])
        #expect(try await rows.next()?.map(\.name) == ["After"])
        #expect(try await detail.next()??.name == "After")
        try test.records.setNotes("New note", for: record.id)
        #expect(try await detail.next()??.notes == "New note")

        _ = try test.records.create(.org, name: "Org")
        #expect(try await counts.next() == [.person: 1, .org: 1])
        try test.records.archive([record.id])
        #expect(try await counts.next() == [.org: 1])
    }

    @Test(.timeLimit(.minutes(1))) func searchResultsUpdateWhenAnInteractionChanges() async throws {
        let test = try TestDatabase()
        let record = try test.records.create(.person, name: "Sample")
        var rows = test.records.observeRows(RecordQuery(searchText: "picnic")).makeAsyncIterator()
        #expect(try await rows.next()?.count == 0)
        try test.addInteraction("Planned the picnic", with: [record.id])
        #expect(try await rows.next()?.count == 1)
    }

    @Test(.timeLimit(.minutes(1))) func lockingEndsEveryObservationAndClosesTheDatabase() async throws {
        let directory = try TemporaryDirectory()
        let session = VaultSession(databaseURL: directory.url.appending(path: "Vault/roster.sqlite"), keyStore: InMemoryKeyStore())
        try session.beginOnboarding()
        try session.finishOnboarding(confirmation: try #require(session.pendingRecoveryKey).groups.suffix(2).joined())
        guard case .unlocked(let database) = session.state else { throw VaultError.notUnlocked }

        let records = RecordRepository(database)
        _ = try records.create(.person, name: "Sample")
        var rows = records.observeRows(RecordQuery()).makeAsyncIterator()
        var counts = records.observeCounts().makeAsyncIterator()
        #expect(try await rows.next()?.count == 1)
        #expect(try await counts.next() == [.person: 1])

        session.lock()
        #expect(try await rows.next() == nil)
        #expect(try await counts.next() == nil)
        #expect(throws: (any Error).self) { try records.rows(RecordQuery()) }
        // Everything is in the main file.
        let wal = try? Data(contentsOf: directory.url.appending(path: "Vault/roster.sqlite-wal"))
        #expect(wal?.isEmpty ?? true)
        // Observing a closed database ends at once instead of waiting forever.
        var late = records.observeRows(RecordQuery()).makeAsyncIterator()
        #expect(try await late.next() == nil)
    }
}
