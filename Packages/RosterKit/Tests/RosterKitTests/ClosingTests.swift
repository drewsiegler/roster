import Foundation
import GRDB
import Synchronization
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

    /// Locking waits for whatever is being read, and names stay on screen until it's done. A preview of the biggest file takes
    /// seconds.
    ///
    /// On threads of its own. With the other tests running, a task can wait so long for its turn that the preview is done.
    @Test func aLongPreviewStopsWhenItCloses() throws {
        let test = try TestDatabase(), imports = test.imports
        let records = (0..<40_000).map { ImportedRecord(kind: .person, name: "Sample Person \($0)", values: [.field(.email): "sample\($0)@example.org"]) }
        let ending = Mutex<Result<Int, any Error>?>(nil), started = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            started.signal()
            let result = Result { try imports.preview(records).rows.count }
            ending.withLock { $0 = result }
            ended.signal()
        }
        started.wait()
        Thread.sleep(forTimeInterval: 0.1)
        try test.database.close()
        ended.wait()
        #expect(throws: DatabaseError.self) { try ending.withLock { try $0?.get() } }
    }
}
