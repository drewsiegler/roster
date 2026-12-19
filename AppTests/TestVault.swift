import Foundation
import RosterKit

/// A real encrypted database in a temporary directory.
@MainActor
final class TestVault {
    let folder = FileManager.default.temporaryDirectory.appending(path: "RosterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let database: AppDatabase
    private let key = DatabaseKey.random()
    private var url: URL { folder.appending(path: "roster.sqlite") }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        database = try AppDatabase(url: folder.appending(path: "roster.sqlite"), key: key)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var records: RecordRepository { RecordRepository(database) }

    /// Closes the database and opens it again, the way locking and unlocking do.
    func reopened() throws -> RecordRepository { RecordRepository(try reopenedDatabase()) }

    func reopenedDatabase() throws -> AppDatabase {
        try database.close()
        return try AppDatabase(url: url, key: key)
    }
}

/// A key store that never touches the Keychain.
final class FakeKeyStore: KeyStore {
    func hasKey() throws -> Bool { true }
    func loadKey(reason: String) async throws -> DatabaseKey { throw KeyStoreError.notFound }
    func saveKey(_ key: DatabaseKey) throws {}
    func deleteKey() throws {}
}

/// Waits for something that happens after a short delay. Gives up after 5 seconds.
@MainActor
func eventually(_ condition: () throws -> Bool) async throws -> Bool {
    for _ in 0..<250 {
        if try condition() { return true }
        try await Task.sleep(for: .milliseconds(20))
    }
    return false
}
