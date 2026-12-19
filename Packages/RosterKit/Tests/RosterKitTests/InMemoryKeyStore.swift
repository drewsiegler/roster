import Foundation
import Synchronization
@testable import RosterKit

/// A key store for tests. It never touches the Keychain and never prompts.
final class InMemoryKeyStore: KeyStore {
    private struct Contents {
        var bytes: Data?
        var loadError: KeyStoreError?
        var saveError: KeyStoreError?
        var prompts: [String] = []
    }

    private let contents = Mutex(Contents())
    /// Runs while the pretend Touch ID prompt is on screen.
    private let duringPrompt = Mutex<(@Sendable () async -> Void)?>(nil)
    private let beforeSave = Mutex<(@Sendable () -> Void)?>(nil)

    var bytes: Data? { contents.withLock { $0.bytes } }
    var prompts: [String] { contents.withLock { $0.prompts } }

    func set(bytes: Data?) { contents.withLock { $0.bytes = bytes } }
    func failLoading(with error: KeyStoreError?) { contents.withLock { $0.loadError = error } }
    func failSaving(with error: KeyStoreError?) { contents.withLock { $0.saveError = error } }
    func whilePrompting(_ action: @escaping @Sendable () async -> Void) { duringPrompt.withLock { $0 = action } }
    func runBeforeSaving(_ action: @escaping @Sendable () -> Void) { beforeSave.withLock { $0 = action } }

    func hasKey() throws -> Bool { bytes != nil }

    func loadKey(reason: String) async throws -> DatabaseKey {
        contents.withLock { $0.prompts.append(reason) }
        await duringPrompt.withLock { $0 }?()
        let (bytes, error) = contents.withLock { ($0.bytes, $0.loadError) }
        if let error { throw error }
        guard let bytes else { throw KeyStoreError.notFound }
        return try DatabaseKey(bytes: bytes)
    }

    func saveKey(_ key: DatabaseKey) throws {
        beforeSave.withLock { $0 }?()
        let bytes = try key.bytes
        try contents.withLock { contents in
            if let error = contents.saveError { throw error }
            contents.bytes = bytes
        }
    }

    func deleteKey() throws { set(bytes: nil) }
}
