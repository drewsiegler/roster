import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// What Drew reads before there's anything in Roster.
@MainActor
struct OnboardingTests {
    @Test func theWelcomeSaysWhatRosterDoesWithRecords() async throws {
        let app = try TestApp(isSetUp: false)
        let window = TestWindow(OnboardingView().environment(app.model))
        defer { window.close() }
        #expect(try await eventually { window.shows("Welcome to Roster") })
        #expect(window.shows("Everything you add is encrypted, and Touch ID opens it."))
        #expect(window.shows("Roster can’t go online. There’s no account, and no copy in the cloud."))
        #expect(window.shows("You’ll save a recovery key next. It’s the only spare key, and nobody can replace it for you."))
        #expect(window.isEnabled("Continue"))
    }

    @Test func theKeyScreenSaysWhereToKeepItAndWhereNotTo() async throws {
        let app = try TestApp(isSetUp: false)
        let window = TestWindow(OnboardingView().environment(app.model))
        defer { window.close() }
        #expect(try await eventually { window.isEnabled("Continue") })
        try window.click("Continue")
        #expect(try await eventually { window.shows("Save your recovery key") })
        #expect(window.shows("Keep it in your password manager, or on paper somewhere safe."))
        #expect(window.shows("Don’t keep it only on this Mac, and don’t take a photo or a screenshot of it."))
    }
}
