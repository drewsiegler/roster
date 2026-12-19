import Foundation
import Testing
@testable import RosterKit

/// `scripts/test.sh` runs these in a release build, because a debug build says nothing about real speed.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ROSTER_PERFORMANCE"] != nil), .serialized)
struct PerformanceTests {
    private static let limit = 100

    @Test func tenThousandRecordsSearchInUnderATenthOfASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        #expect(try test.records.rows(RecordQuery()).count == 10_000)

        for (text, matches) in [("zanzibar", 1), ("sample", 10_000), ("sa", 10_000), ("tanger picnic", nil)] as [(String, Int?)] {
            let (typical, slowest, count) = try time { try test.records.rows(RecordQuery(searchText: text)).count }
            print("SPEED search \"\(text)\": \(count) found, typical \(typical) ms, slowest \(slowest) ms")
            // The typical run, because the slowest one depends on what else the Mac is doing.
            #expect(typical < Self.limit, "search \(text)")
            if let matches { #expect(count == matches) }
        }
        for field in [RecordField.name, .email, .engagement, .tags, .updatedAt] {
            let (typical, slowest, count) = try time { try test.records.rows(RecordQuery(sort: RecordSort(field: field, ascending: false))).count }
            print("SPEED sort all by \(field.rawValue): \(count) rows, typical \(typical) ms, slowest \(slowest) ms")
        }
    }

    /// Roster can't do anything else while it deletes, and that includes locking itself.
    @Test func deletingAThousandRecordsForeverTakesUnderASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        let ids = try test.records.rows(RecordQuery()).prefix(1_000).map(\.id)
        try test.records.archive(ids)
        for count in [1, 999] {
            let start = ContinuousClock.now
            try test.records.deleteForever(Array(count == 1 ? ids.prefix(1) : ids.suffix(999)))
            let took = Int((ContinuousClock.now - start) / .milliseconds(1))
            print("SPEED delete \(count) forever: \(took) ms")
            #expect(took < 1_000)
        }
        #expect(try test.records.rows(RecordQuery()).count == 9_000)
    }

    /// Roster backs up and checks the backup while it locks, with the records still on screen.
    @Test @MainActor func lockingWithTenThousandRecordsTakesUnderASecond() async throws {
        let directory = try TemporaryDirectory()
        let session = VaultSession(databaseURL: directory.url.appending(path: "Vault/roster.sqlite"), keyStore: InMemoryKeyStore())
        try session.beginOnboarding()
        try session.finishOnboarding(confirmation: #require(session.pendingRecoveryKey).groups.suffix(2).joined())
        try SampleData.generate(count: 10_000, into: #require(session.database))
        for round in 1...3 {
            let start = ContinuousClock.now
            session.lock()
            let took = Int((ContinuousClock.now - start) / .milliseconds(1))
            print("SPEED lock and back up, round \(round): \(took) ms")
            #expect(took < 1_000)
            #expect(session.lastBackupFailure == nil)
            try await session.unlock(reason: "test")
            _ = try RecordRepository(#require(session.database)).create(.person, name: "Sample")
        }
    }

    private func time(_ work: () throws -> Int) throws -> (typical: Int, slowest: Int, result: Int) {
        var times: [Duration] = []
        var result = 0
        for _ in 0..<20 {
            let start = ContinuousClock.now
            result = try work()
            times.append(ContinuousClock.now - start)
        }
        times.sort()
        return (Int(times[10] / .milliseconds(1)), Int(times[19] / .milliseconds(1)), result)
    }
}
