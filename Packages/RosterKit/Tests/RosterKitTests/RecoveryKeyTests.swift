import Foundation
import Testing
@testable import RosterKit

struct RecoveryKeyTests {
    /// SHA-256 of "obviously fake example key". The text below came from a separate Python implementation.
    private static let exampleBytes: [UInt8] = [
        107, 16, 249, 7, 116, 90, 151, 102, 109, 113, 134, 106, 138, 235, 185, 48,
        82, 155, 160, 164, 201, 70, 169, 155, 154, 201, 59, 101, 245, 153, 102, 107,
    ]
    private static let exampleText = "DC8F-J1VM-BABP-CVBH-GSN8-NTXS-6199-Q854-S53A-K6WT-S4XP-BXCS-CSNG-P542"

    private func example() throws -> RecoveryKey {
        try RecoveryKey(for: DatabaseKey(bytes: Self.exampleBytes))
    }

    @Test func matchesTheIndependentImplementation() throws {
        #expect(try example().formatted == Self.exampleText)
    }

    @Test func hasFourteenGroupsOfFour() throws {
        let groups = try RecoveryKey(for: .random()).groups
        #expect(groups.count == 14)
        #expect(groups.allSatisfy { $0.count == 4 })
    }

    @Test func turnsBackIntoTheSameKey() throws {
        for _ in 0..<50 {
            let key = DatabaseKey.random()
            let parsed = try RecoveryKey.databaseKey(from: RecoveryKey(for: key).formatted)
            #expect(try parsed.bytes == key.bytes)
        }
        for edge in [[UInt8](repeating: 0, count: 32), [UInt8](repeating: 255, count: 32)] {
            let text = try RecoveryKey(for: DatabaseKey(bytes: edge)).formatted
            #expect(try RecoveryKey.databaseKey(from: text).bytes == Data(edge))
        }
    }

    @Test(arguments: [
        "dc8f j1vm babp cvbh gsn8 ntxs 6199 q854 s53a k6wt s4xp bxcs csng p542", // lowercase, spaces
        "DC8FJ1VMBABPCVBHGSN8NTXS6199Q854S53AK6WTS4XPBXCSCSNGP542", // no separators
        "  DC8F–JIVM—BABP-CVBH-GSN8-NTXS-6l99-Q854-S53A-K6WT\n-S4XP-BXCS-CSNG-P542 \n", // I and l for 1, curly dashes
    ])
    func readsItHoweverItWasTyped(text: String) throws {
        #expect(try RecoveryKey.databaseKey(from: text).bytes == Data(Self.exampleBytes))
    }

    @Test func reportsAMissingOrExtraGroup() {
        #expect(throws: RecoveryKey.ParseError.wrongLength) { try RecoveryKey.databaseKey(from: "") }
        #expect(throws: RecoveryKey.ParseError.wrongLength) {
            try RecoveryKey.databaseKey(from: String(Self.exampleText.dropLast(5)))
        }
        #expect(throws: RecoveryKey.ParseError.wrongLength) {
            try RecoveryKey.databaseKey(from: Self.exampleText + "-0000")
        }
    }

    @Test func reportsCharactersItNeverUses() {
        #expect(throws: RecoveryKey.ParseError.invalidCharacter) {
            try RecoveryKey.databaseKey(from: "U" + Self.exampleText.dropFirst())
        }
        #expect(throws: RecoveryKey.ParseError.invalidCharacter) {
            try RecoveryKey.databaseKey(from: "é" + Self.exampleText.dropFirst())
        }
    }

    /// Every single-character typo and every swap of two neighbors has to be caught for this key.
    @Test func catchesTypos() {
        let characters = Array(Self.exampleText.filter { $0 != "-" })
        for index in characters.indices {
            for replacement in "0123456789ABCDEFGHJKMNPQRSTVWXYZ" where replacement != characters[index] {
                var typo = characters
                typo[index] = replacement
                #expect(throws: RecoveryKey.ParseError.checksumMismatch) { try RecoveryKey.databaseKey(from: String(typo)) }
            }
            if index + 1 < characters.count, characters[index] != characters[index + 1] {
                var swapped = characters
                swapped.swapAt(index, index + 1)
                #expect(throws: RecoveryKey.ParseError.checksumMismatch) { try RecoveryKey.databaseKey(from: String(swapped)) }
            }
        }
    }

    @Test func isConfirmedByItsLastTwoGroups() throws {
        let key = try example()
        for typed in ["CSNG-P542", "csng p542", " CSNGP542 "] { #expect(key.isConfirmed(by: typed)) }
        for typed in ["", "P542", "BXCS-CSNG", "CSNG-P543", Self.exampleText] { #expect(!key.isConfirmed(by: typed)) }
    }

    @Test func neverPrintsItself() throws {
        let key = try example()
        var dumped = ""
        dump(key, to: &dumped)
        for text in ["\(key)", String(reflecting: key), dumped] { #expect(!text.contains("DC8F")) }
    }
}
