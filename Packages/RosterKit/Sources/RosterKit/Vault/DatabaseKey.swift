import CryptoKit
import Foundation
import Synchronization

/// The 256-bit key that encrypts the database, and the only owner of its bytes while the app is unlocked.
///
/// The bytes live in a CryptoKit `SymmetricKey`, which overwrites its memory when it's freed. `wipe()` frees it.
public final class DatabaseKey: Sendable {
    public struct InvalidLength: Error {}
    public struct Wiped: Error {}

    public static let byteCount = 32

    private let key: Mutex<SymmetricKey?>

    public init(bytes: some ContiguousBytes) throws {
        let key = SymmetricKey(data: bytes)
        guard key.bitCount == Self.byteCount * 8 else { throw InvalidLength() }
        self.key = Mutex(key)
    }

    private init(_ key: SymmetricKey) {
        self.key = Mutex(key)
    }

    public static func random() -> DatabaseKey {
        DatabaseKey(SymmetricKey(size: .bits256))
    }

    /// Another owner of the same key, so that wiping one leaves the other.
    func copy() throws -> DatabaseKey {
        try key.withLock { key in
            guard let key else { throw Wiped() }
            return DatabaseKey(key)
        }
    }

    /// True if both are the same key. A wiped key matches nothing.
    func matches(_ other: DatabaseKey) -> Bool {
        guard let mine = key.withLock({ $0 }), let theirs = other.key.withLock({ $0 }) else { return false }
        return mine == theirs
    }

    /// Drops the key. Everything that needs it throws `Wiped` from then on.
    public func wipe() {
        key.withLock { $0 = nil }
    }

    /// A copy of the key. Overwrite it as soon as you're done with it.
    var bytes: Data {
        get throws {
            try key.withLock { key in
                guard let key else { throw Wiped() }
                return key.withUnsafeBytes { Data($0) }
            }
        }
    }

    /// The key in SQLCipher's raw form, `x'<64 hex digits>'`, which skips passphrase-based key derivation.
    ///
    /// This is `Data` rather than `String` so the caller can overwrite it after use.
    var rawKeyPassphrase: Data {
        get throws {
            var bytes = try bytes
            defer { bytes.resetBytes(in: bytes.indices) }
            let digits = Array("0123456789abcdef".utf8)
            var passphrase = Data(capacity: Self.byteCount * 2 + 3)
            passphrase.append(contentsOf: "x'".utf8)
            for byte in bytes {
                passphrase.append(digits[Int(byte >> 4)])
                passphrase.append(digits[Int(byte & 0x0f)])
            }
            passphrase.append(contentsOf: "'".utf8)
            return passphrase
        }
    }
}

/// Keeps the key out of logs, test output and `dump`.
extension DatabaseKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "DatabaseKey(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
