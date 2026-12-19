import Foundation
import LocalAuthentication
import Security

/// Keeps the key in the data-protection Keychain, behind Touch ID or the Mac password.
///
/// Don't change the item's format without asking Drew. Tests use an in-memory store, because reading this one prompts.
public struct KeychainKeyStore: KeyStore {
    private static let account = "database-key"

    private let service: String

    /// - Parameter service: The app's bundle ID, so Debug and Release keep separate items.
    public init(service: String) {
        self.service = service
    }

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrSynchronizable: false,
            kSecAttrService: service,
            kSecAttrAccount: Self.account,
        ]
    }

    public func hasKey() throws -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = query
        query[kSecReturnData] = true
        query[kSecUseAuthenticationContext] = context
        switch SecItemCopyMatching(query as CFDictionary, nil) {
        case errSecSuccess, errSecInteractionNotAllowed: return true
        case errSecItemNotFound: return false
        case let status: throw KeyStoreError.failed(status)
        }
    }

    public func loadKey(reason: String) async throws -> DatabaseKey {
        // A new context every time, so an earlier Touch ID is never reused. Apple allows using it from any thread.
        nonisolated(unsafe) let context = LAContext()
        context.localizedReason = reason
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // SecItemCopyMatching blocks until Drew answers the prompt.
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try copyKey(context: context) })
                }
            }
        } onCancel: {
            context.invalidate()
        }
    }

    private func copyKey(context: LAContext) throws -> DatabaseKey {
        var query = query
        query[kSecReturnData] = true
        query[kSecUseAuthenticationContext] = context
        var item: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &item) {
        case errSecSuccess: break
        case errSecItemNotFound: throw KeyStoreError.notFound
        case errSecUserCanceled: throw KeyStoreError.canceled
        case let status: throw KeyStoreError.failed(status)
        }
        guard var data = item as? Data else { throw KeyStoreError.failed(errSecDecode) }
        defer { data.resetBytes(in: data.indices) }
        return try DatabaseKey(bytes: data)
    }

    public func saveKey(_ key: DatabaseKey) throws {
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil)
        else { throw KeyStoreError.failed(errSecParam) }
        var bytes = try key.bytes
        defer { bytes.resetBytes(in: bytes.indices) }

        try deleteKey()
        var item = query
        item[kSecAttrAccessControl] = access
        item[kSecValueData] = bytes
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeyStoreError.failed(status) }
    }

    public func deleteKey() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeyStoreError.failed(status) }
    }
}
