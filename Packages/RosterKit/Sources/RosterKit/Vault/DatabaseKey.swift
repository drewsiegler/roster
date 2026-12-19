import Foundation

/// The 256-bit key that encrypts the database.
public struct DatabaseKey: Sendable {
    public struct InvalidLength: Error {}

    public static let byteCount = 32

    private let bytes: [UInt8]

    public init(bytes: [UInt8]) throws {
        guard bytes.count == Self.byteCount else { throw InvalidLength() }
        self.bytes = bytes
    }

    /// The key in SQLCipher's raw form, `x'<64 hex digits>'`, which skips passphrase-based key derivation.
    ///
    /// This is `Data` rather than `String` so the caller can overwrite it after use.
    var rawKeyPassphrase: Data {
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

/// Keeps the key out of logs, test output and `dump`.
extension DatabaseKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "DatabaseKey(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
