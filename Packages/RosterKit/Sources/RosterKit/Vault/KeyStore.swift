import Foundation

/// Where the database key is kept between launches. The app uses the Keychain, and tests use memory.
public protocol KeyStore: Sendable {
    /// Whether a key is stored. Never prompts.
    func hasKey() throws -> Bool
    /// Prompts for Touch ID or the Mac password every time, showing `reason`.
    func loadKey(reason: String) async throws -> DatabaseKey
    /// Stores `key`, replacing any key that's there.
    func saveKey(_ key: DatabaseKey) throws
    func deleteKey() throws
}

public enum KeyStoreError: Error, Equatable {
    case notFound
    case canceled
    case failed(OSStatus)
}
