import CryptoKit
import Foundation

/// The database key written out for a person: 13 groups of four characters, then a checksum group.
///
/// Don't change this encoding without asking Drew. Recovery keys that are already saved have to keep working.
public struct RecoveryKey: Sendable {
    public enum ParseError: Error, Equatable {
        case wrongLength, invalidCharacter, checksumMismatch
    }

    public static let groupCount = 14
    public static let groupLength = 4
    /// How many groups, counted from the end, Drew types to show he saved the key.
    public static let confirmationGroupCount = 2

    private static let checksumLabel = Data("roster-recovery-key-v1".utf8)

    public let groups: [String]

    public init(for key: DatabaseKey) throws {
        var bytes = try key.bytes
        defer { bytes.resetBytes(in: bytes.indices) }
        let characters = Array(Self.encode(bytes))
        groups = stride(from: 0, to: characters.count, by: Self.groupLength).map {
            String(characters[$0..<$0 + Self.groupLength])
        }
    }

    public var formatted: String { groups.joined(separator: "-") }

    /// Reads a typed or pasted recovery key. Case, spaces and dashes don't matter.
    public static func databaseKey(from text: String) throws -> DatabaseKey {
        let characters = CrockfordBase32.normalize(text)
        guard characters.count == groupCount * groupLength else { throw ParseError.wrongLength }
        guard var bytes = CrockfordBase32.decode(characters.dropLast(groupLength)) else { throw ParseError.invalidCharacter }
        defer { for index in bytes.indices { bytes[index] = 0 } }
        guard CrockfordBase32.decode(characters.suffix(groupLength)) != nil else { throw ParseError.invalidCharacter }
        // Comparing the whole text also catches a typo in the last key character's unused bits.
        guard Array(encode(bytes)) == characters else { throw ParseError.checksumMismatch }
        return try DatabaseKey(bytes: bytes)
    }

    /// Whether `typed` is the last two groups.
    public func isConfirmed(by typed: String) -> Bool {
        CrockfordBase32.normalize(typed) == groups.suffix(Self.confirmationGroupCount).flatMap { Array($0) }
    }

    private static func encode(_ bytes: some Sequence<UInt8>) -> String {
        let bytes = Array(bytes)
        // Four characters hold the first 20 bits of the digest.
        let digest = SHA256.hash(data: checksumLabel + bytes)
        return CrockfordBase32.encode(bytes) + CrockfordBase32.encode(digest.prefix(3)).prefix(groupLength)
    }
}

/// Keeps the recovery key out of logs, test output and `dump`.
extension RecoveryKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "RecoveryKey(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
