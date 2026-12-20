import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Roster → Settings → Lists.
@MainActor
struct ListSettingsTests {
    private let test: TestApp
    private var records: RecordsModel { test.model.records! }

    init() throws { test = try TestApp() }

    private func tab() async throws -> TestWindow {
        let window = TestWindow(ListSettingsView().frame(width: 580).environment(test.model))
        #expect(try await eventually { window.shows("People at") })
        return window
    }

    /// Someone at each level who was last contacted this long ago.
    private func add(_ rank: Int, daysAgo days: Int) throws {
        let id = try records.records.create(.person, name: "Level \(rank), \(days) days").id
        _ = try records.records.setEngagement(rank, for: [id])
        let at = Timestamp.string(from: Calendar.current.date(byAdding: .day, value: -days, to: .now)!)
        _ = try records.interactions.save(LogDraft(details: .init(type: .call, occurredAt: at, summary: "", body: ""), participants: [.record(id)]))
    }

    @Test func itStartsAtVolunteerAndNinetyDays() async throws {
        #expect(test.model.settings.goingCold == GoingCold(minimumRank: 3, days: 90))
        #expect(records.goingCold == test.model.settings.goingCold)
        #expect(records.coldLevel?.name == "Volunteer")
        let window = try await tab()
        #expect(window.shows("or above, with no contact in"))
        window.close()
    }

    @Test func changingItChangesTheOpenList() async throws {
        try add(3, daysAgo: 100)
        try add(3, daysAgo: 40)
        try add(2, daysAgo: 100)
        records.section = .goingCold
        #expect(try await eventually { records.rows.map(\.name) == ["Level 3, 100 days"] })
        test.model.setGoingCold(GoingCold(minimumRank: 3, days: 30))
        #expect(try await eventually { records.rows.count == 2 })
        test.model.setGoingCold(GoingCold(minimumRank: 2, days: 30))
        #expect(try await eventually { records.rows.count == 3 })
        #expect(!records.hasFilters)
        test.model.setGoingCold(GoingCold(minimumRank: 4, days: 30))
        #expect(try await eventually { records.rows.isEmpty })
    }

    @Test func itIsChosenWithTheKeyboard() async throws {
        let window = try await tab()
        #expect(try await eventually { window.window.firstResponder !== window.window })
        try window.press(.down)
        #expect(try await eventually { test.model.settings.goingCold.minimumRank == 4 })
        // Until the menu shows it.
        try await Task.sleep(for: .milliseconds(100))
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(100))
        try window.press(.up)
        #expect(try await eventually { test.model.settings.goingCold == GoingCold(minimumRank: 4, days: 60) }, "\(test.model.settings.goingCold)")
        window.close()
    }

    @Test func itSurvivesARelaunch() async throws {
        test.model.setGoingCold(GoingCold(minimumRank: 5, days: 180))
        // These two numbers are all that's written outside the encrypted database.
        #expect(test.defaults.integer(forKey: "goingColdLevel") == 5 && test.defaults.integer(forKey: "goingColdDays") == 180)
        test.relaunch()
        try await test.model.unlock()
        #expect(records.goingCold == GoingCold(minimumRank: 5, days: 180))
    }

    @Test(arguments: [0, -3, 45, 1_000_000]) func aDamagedNumberOfDaysIsIgnored(days: Int) {
        test.defaults.set(days, forKey: "goingColdDays")
        #expect(AppSettings(defaults: test.defaults).goingCold.days == 90)
    }

    /// The nearest level above has the same people in it.
    @Test func aLevelThatIsGoneMeansTheNextOneUp() async throws {
        for (rank, name) in [(-4, "Volunteer"), (0, "Volunteer"), (99, "Core")] {
            test.defaults.set(rank, forKey: "goingColdLevel")
            records.goingCold = AppSettings(defaults: test.defaults).goingCold
            #expect(records.coldLevel?.name == name, "\(rank)")
        }
        try add(5, daysAgo: 100)
        records.section = .goingCold
        #expect(try await eventually { records.rows.count == 1 })
    }

    @Test func lockingHidesTheLevels() async throws {
        let window = TestWindow(SettingsView().environment(test.model))
        #expect(try await eventually { window.shows("Lock when idle for") })
        test.model.lock(.menu)
        #expect(try await eventually { window.shows("Roster is locked") })
        window.close()
        let tab = TestWindow(ListSettingsView().environment(test.model))
        try await Task.sleep(for: .milliseconds(100))
        #expect(!tab.shows("People at"))
        tab.close()
    }
}
