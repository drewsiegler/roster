import Foundation
import GRDB
import Testing
@testable import RosterKit

/// Locking closes the database, and an export or an import can still be busy with it in the background.
@Suite struct ClosingTests {
    /// Starts work that goes on until it fails, closes the database under it, and says how the work ended.
    private func close(during work: @escaping @Sendable (RecordRepository) throws -> Void) async throws -> [ResultCode?] {
        var endings: [ResultCode?] = []
        for _ in 0..<25 {
            let test = try TestDatabase()
            for number in 0..<20 { _ = try test.records.create(.person, name: "Sample Person \(number)") }
            let records = test.records
            let workers = (0..<3).map { _ in Task.detached { while true { try work(records) } } }
            try await Task.sleep(for: .milliseconds(4))
            try test.database.close()
            for worker in workers {
                do { try await worker.value } catch { endings.append((error as? DatabaseError)?.resultCode) }
            }
        }
        return endings
    }

    @Test func readingWhileItClosesFailsInsteadOfCrashing() async throws {
        let endings = try await close { _ = try $0.rows(RecordQuery()) }
        #expect(endings.count == 75 && endings.allSatisfy { $0 == .SQLITE_MISUSE })
    }

    @Test func writingWhileItClosesFailsInsteadOfCrashing() async throws {
        let endings = try await close { _ = try $0.create(.person, name: "Late Person") }
        #expect(endings.count == 75 && endings.allSatisfy { $0 == .SQLITE_MISUSE })
    }
}
