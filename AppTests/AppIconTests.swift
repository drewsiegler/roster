import AppKit
import Testing
@testable import Roster

/// The tests run in the Debug copy. `scripts/build.sh` checks the same thing in both builds.
@MainActor
struct AppIconTests {
    @Test func theDebugCopyHasItsOwnIcon() throws {
        let info = try #require(Bundle.main.infoDictionary)
        #expect(info["CFBundleIconName"] as? String == "RosterDebug")
        #expect(NSImage(named: "RosterDebug") != nil)
        // Only its own: the real copy's icon isn't in here to be picked by mistake.
        #expect(NSImage(named: "Roster") == nil)
    }
}
