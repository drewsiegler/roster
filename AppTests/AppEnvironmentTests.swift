import Foundation
import RosterKit
import Testing

/// These run inside the Debug app, so they see its real bundle and sandbox.
struct AppEnvironmentTests {
    @Test func debugBuildHasItsOwnBundleID() {
        #expect(Bundle.main.bundleIdentifier == "io.github.drewsiegler.roster.debug")
    }

    @Test func runsInItsOwnSandboxContainer() {
        let home = NSHomeDirectory()
        #expect(home.hasSuffix("/Library/Containers/io.github.drewsiegler.roster.debug/Data"))
    }

    @Test func declaresNoURLSchemes() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") == nil)
    }

    @Test func opensAnEncryptedDatabaseInsideTheSandbox() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path(percentEncoded: false) + suffix)
            }
        }
        let database = try AppDatabase(url: url, key: DatabaseKey(bytes: [UInt8](repeating: 9, count: 32)))
        #expect(try database.cipherVersion() != nil)
        try database.close()
    }
}
