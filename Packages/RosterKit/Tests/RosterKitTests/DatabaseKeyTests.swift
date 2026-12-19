import Foundation
import Testing
@testable import RosterKit

struct DatabaseKeyTests {
    @Test(arguments: [0, 16, 31, 33, 64])
    func rejectsAKeyThatIsNot32Bytes(count: Int) {
        #expect(throws: DatabaseKey.InvalidLength.self) {
            try DatabaseKey(bytes: [UInt8](repeating: 7, count: count))
        }
    }

    @Test func formatsItselfAsASQLCipherRawKey() throws {
        let key = try DatabaseKey(bytes: [0x00, 0x0a, 0xff] + [UInt8](repeating: 0x1b, count: 29))
        let expected = "x'000aff" + String(repeating: "1b", count: 29) + "'"
        #expect(String(decoding: try key.rawKeyPassphrase, as: UTF8.self) == expected)
    }

    @Test func randomKeysAre32BytesAndDiffer() throws {
        let first = try DatabaseKey.random().bytes
        let second = try DatabaseKey.random().bytes
        #expect(first.count == 32)
        #expect(first != second)
    }

    @Test func givesNothingBackAfterBeingWiped() throws {
        let key = DatabaseKey.random()
        key.wipe()
        #expect(throws: DatabaseKey.Wiped.self) { try key.bytes }
        #expect(throws: DatabaseKey.Wiped.self) { try key.rawKeyPassphrase }
        key.wipe() // Wiping twice is harmless.
    }

    /// Swift prints stored properties by default, which would put the key in logs and test output.
    @Test func neverPrintsItsBytes() throws {
        let key = try DatabaseKey(bytes: [UInt8](repeating: 173, count: 32))
        var dumped = ""
        dump(key, to: &dumped)
        for text in ["\(key)", String(reflecting: key), dumped, "\([key])"] {
            #expect(!text.contains("173"))
            #expect(!text.lowercased().contains("adad"))
        }
    }
}
