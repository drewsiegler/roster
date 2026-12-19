import Foundation
import Testing
@testable import Roster

@MainActor
struct AppSettingsTests {
    private let name = "AppSettingsTests-\(UUID().uuidString)"

    @Test func startsWithTheAgreedDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.idleMinutes == 5)
        #expect(settings.hidesFromScreenSharing)
    }

    @Test func remembersChanges() throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        settings.idleMinutes = 15
        settings.hidesFromScreenSharing = false
        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.idleMinutes == 15)
        #expect(!reloaded.hidesFromScreenSharing)
    }

    /// A damaged setting must not turn the idle lock off.
    @Test(arguments: [0, -5, 100_000])
    func ignoresAnIdleTimeThatIsNotAChoice(minutes: Int) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(minutes, forKey: "idleMinutes")
        #expect(AppSettings(defaults: defaults).idleMinutes == 5)
    }
}
