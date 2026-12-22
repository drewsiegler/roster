import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Roster → Settings → Ladders, and what the rest of Roster does when a ladder changes.
@MainActor
struct LadderSettingsTests {
    private let test: TestApp
    private var records: RecordsModel { test.model.records! }
    private var ladders: LaddersModel { records.ladders }
    private let people = LaddersModel.Ladder(kind: .person)
    private let orgs = LaddersModel.Ladder(kind: .org)
    private let opposed = LaddersModel.Ladder(kind: .org, isAdversarial: true)

    init() throws { test = try TestApp() }

    private func tab() async throws -> TestWindow {
        let window = TestWindow(LadderSettingsView().frame(width: 580).environment(test.model))
        // The cursor starts in the first level.
        #expect(try await eventually { window.focus == "Core" && ladders.current?.level.name == "Core" },
            "\(window.focus ?? "no field") \(ladders.current?.level.name ?? "no level") \(ladders.uses.count) \(String(describing: window.window.firstResponder).prefix(90))")
        return window
    }

    @discardableResult
    private func add(_ name: String, _ kind: RecordKind = .person, rank: Int?) throws -> String {
        let id = try records.records.create(kind, name: name).id
        if let rank { _ = try records.records.setEngagement(rank, for: [id]) }
        return id
    }

    private func names(_ ladder: LaddersModel.Ladder) -> [String] { ladders.levels(of: ladder).map(\.level.name) }

    private func use(_ name: String) throws -> LevelUse { try #require(ladders.uses.first { $0.level.name == name }) }

    /// What the table shows for each record.
    private var shown: [String: String] {
        Dictionary(uniqueKeysWithValues: records.rows.map { ($0.name, $0.display(.engagement, levels: records.levels)) })
    }

    /// Keeps the model up to date without a window.
    private func follow() async throws -> Task<Void, Never> {
        let ladders = ladders
        let task = Task { await ladders.follow() }
        #expect(try await eventually { ladders.uses.count == 15 })
        return task
    }

    // MARK: The tab

    @Test func theStrongestIsAtTheTopWithItsCount() async throws {
        try add("A", rank: 5)
        try add("B", .org, rank: -3)
        let archived = try add("C", .org, rank: -3)
        _ = try records.records.archive([archived])
        let window = try await tab()
        #expect(names(people) == ["Core", "Leader", "Volunteer", "Supporter", "Contact"])
        #expect(names(orgs).first == "Core partner" && names(opposed).first == "Lead adversary")
        #expect(try use("Core").count == 1 && use("Adversary").count == 2 && use("Wary").count == 0)
        #expect(window.shows("People") && window.shows("Orgs") && window.shows("Orgs (Adversarial)"))
        window.close()
    }

    @Test func renamingInPlace() async throws {
        try add("A", rank: 5)
        #expect(try await eventually { shown == ["A": "Core"] })
        let window = try await tab()
        try window.type("Organizer")
        // Nothing is saved until the cursor leaves.
        #expect(records.levels[.person]?.last?.name == "Core")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { records.levels[.person]?.last?.name == "Organizer" })
        #expect(shown == ["A": "Organizer"])
        #expect(try await eventually { names(people).first == "Organizer" })

        try window.press(.tab)
        #expect(try await eventually { window.focus == "Leader" })
        try window.type("Captain")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.tab)
        #expect(try await eventually { names(people)[1] == "Captain" && window.focus == "Volunteer" })

        func typed() -> String? { (window.window.firstResponder as? NSTextView)?.string }
        #expect(try await eventually { ladders.current?.level.name == "Volunteer" })
        try window.type("Nope")
        // Esc in the same instant as the last letter would come before SwiftUI has drawn it.
        try await Task.sleep(for: .milliseconds(200))
        #expect(ladders.text(ladders.current!.level) == "Nope")
        try window.press(.escape)
        #expect(try await eventually { typed() == "Volunteer" })
        try window.press(.tab)
        #expect(try await eventually { window.focus == "Supporter" })
        #expect(names(people) == ["Organizer", "Captain", "Volunteer", "Supporter", "Contact"])
        window.close()
    }

    @Test func aNameThatCannotBeUsedGoesBack() async throws {
        let window = try await tab()
        try window.type("leader")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { window.shows("Another level is already called that, so the name didn’t change. Choose a different one.") })
        #expect(ladders.text(try use("Core").level) == "Core")
        // The next thing that works clears it.
        ladders.type("Organizer", for: try use("Core").level)
        ladders.saveNames()
        #expect(try await eventually { !window.shows("Another level is already called that") })
        ladders.type("  ", for: try use("Leader").level)
        ladders.saveNames()
        #expect(try await eventually { window.shows("A level needs a name, so it didn’t change.") })
        #expect(records.levels[.person]?.map(\.name).suffix(2) == ["Leader", "Organizer"])
        window.close()
    }

    @Test func addingWithTheKeyboard() async throws {
        let window = try await tab()
        try window.press(.tab)
        #expect(try await eventually { window.focus == "Leader" && ladders.current?.level.name == "Leader" })
        try window.press(.commandN)
        #expect(try await eventually { window.focus == "Like Organizer" })
        try window.type("Captain")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { names(people) == ["Core", "Captain", "Leader", "Volunteer", "Supporter", "Contact"] })
        #expect(try await eventually { window.window.attachedSheet == nil && window.focus == "Captain" })
        window.close()
    }

    /// The sheet's menus have to work without the mouse too.
    @Test func addingAtTheBottomOfAnotherLadder() async throws {
        let window = try await tab()
        try window.press(.commandN)
        #expect(try await eventually { window.focus == "Like Organizer" })
        try window.type("Skeptical")
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(100))
        for _ in 1...2 {
            try window.press(.down)
            try await Task.sleep(for: .milliseconds(100))
        }
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(100))
        for _ in 1...6 {
            try window.press(.down)
            try await Task.sleep(for: .milliseconds(50))
        }
        try window.press(.enter)
        #expect(try await eventually { names(opposed).last == "Skeptical" && names(opposed).count == 6 })
        #expect(names(people).count == 5 && names(orgs).count == 5)
        window.close()
    }

    @Test func whatIsWrongStaysInTheSheet() async throws {
        let window = try await tab()
        for name in ["Six", "Seven"] { #expect(ladders.add(name, to: people, above: 5) == nil) }
        #expect(try await eventually { names(people).count == 7 })
        try window.press(.commandN)
        #expect(try await eventually { window.focus == "Like Organizer" })
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type a name.") })
        try window.type("Eight")
        #expect(try await eventually { !window.shows("Type a name.") })
        try window.press(.enter)
        #expect(try await eventually { window.shows("A ladder holds up to 7 levels. Remove one first.") })
        #expect(names(people).count == 7 && ladders.sheet != nil)
        window.close()
    }

    @Test func removingALevelNobodyIsOn() async throws {
        let window = try await tab()
        try window.press(.commandR)
        #expect(try await eventually { names(people) == ["Leader", "Volunteer", "Supporter", "Contact"] })
        #expect(ladders.sheet == nil)
        // So pressing it again takes the next one.
        #expect(try await eventually { window.focus == "Leader" })
        window.close()
    }

    @Test func removingALevelInUseAsksWhereItsRecordsGo() async throws {
        for name in ["A", "B"] { try add(name, rank: 5) }
        #expect(try await eventually { shown.count == 2 })
        let window = try await tab()
        #expect(try await eventually { (try? use("Core").count) == 2 })
        try window.press(.commandR)
        #expect(try await eventually { window.shows("Remove “Core”?") && window.shows("2 people are on this level.") })
        #expect(names(people).count == 5)
        try window.press(.enter)
        // It starts on the next one down.
        #expect(try await eventually { names(people) == ["Leader", "Volunteer", "Supporter", "Contact"] })
        #expect(shown == ["A": "Leader", "B": "Leader"])
        #expect(try await eventually { (try? use("Leader").count) == 2 })

        #expect(try await eventually { window.window.attachedSheet == nil && window.focus == "Leader" })
        try window.press(.commandR)
        #expect(try await eventually { window.shows("Remove “Leader”?") })
        // Volunteer, Supporter, Contact, then no level.
        for _ in 1...3 {
            try window.press(.down)
            try await Task.sleep(for: .milliseconds(100))
        }
        try window.press(.enter)
        #expect(try await eventually { names(people) == ["Volunteer", "Supporter", "Contact"] })
        #expect(shown == ["A": "", "B": ""])
        window.close()
    }

    @Test func escKeepsTheLevel() async throws {
        try add("A", rank: 5)
        let window = try await tab()
        #expect(try await eventually { (try? use("Core").count) == 1 })
        try window.press(.commandR)
        #expect(try await eventually { window.shows("Remove “Core”?") && window.shows("1 person is on this level.") })
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { ladders.sheet == nil })
        #expect(names(people).count == 5)
        window.close()
    }

    @Test func theLastLevelStaysButOpposedOnesCanAllGo() async throws {
        let following = try await follow()
        defer { following.cancel() }
        for (ladder, left) in [(people, 1), (orgs, 1), (opposed, 0)] {
            for count in stride(from: 4, through: left, by: -1) {
                ladders.askToRemove(ladders.levels(of: ladder)[0])
                #expect(try await eventually { names(ladder).count == count })
            }
        }
        #expect(!ladders.canRemove(ladders.levels(of: people)[0]) && !ladders.canRemove(ladders.levels(of: orgs)[0]))
        ladders.askToRemove(ladders.levels(of: people)[0])
        #expect(ladders.problem == "People need at least one level. Rename this one instead.")
        // And they can come back.
        #expect(ladders.add("Wary", to: opposed, above: nil) == nil)
        #expect(try await eventually { names(opposed) == ["Wary"] })
    }

    /// With the last opposing level gone, orgs have no Adversarial heading anywhere.
    @Test func theLowestLevelsRecordsStartAtNoLevel() async throws {
        try add("A", .org, rank: -1)
        let following = try await follow()
        defer { following.cancel() }
        let wary = try use("Wary")
        #expect(ladders.destinations(for: wary).map(\.name) == ["Lead adversary", "Opposing coalition", "Adversary", "Unfriendly", "No level"])
        #expect(ladders.firstDestination(for: wary) == 0)
        #expect(ladders.firstDestination(for: try use("Adversary")) == -2)
    }

    // MARK: What follows

    @Test func everythingThatShowsALevelFollows() async throws {
        let ids = try (1...5).map { (rank: Int) in try add("On \(rank)", rank: rank) }
        #expect(try await eventually { records.rows.count == 5 })
        let before = shown
        records.selection = [ids[3]]
        records.query.engagement = .atLeast(3)
        #expect(try await eventually { records.rows.count == 3 })

        #expect(ladders.add("New one", to: people, above: 2) == nil)
        // Right away, and after the list has caught up.
        for _ in 1...2 {
            for (name, level) in shown { #expect(level == before[name]!, "\(name)") }
            #expect(records.query.engagement == .atLeast(4))
            #expect(records.detail?.engagementRank == 5)
            try await Task.sleep(for: .milliseconds(300))
            #expect(shown.count == 3)
        }
        #expect(records.levels[.person]?.map(\.name) == ["Contact", "Supporter", "New one", "Volunteer", "Leader", "Core"])

        // The level it filtered by goes, and so does the filter.
        let volunteer = try #require(records.levels[.person]?[3])
        ladders.remove(LevelUse(level: volunteer, count: 1), movingTo: 1)
        #expect(records.query.engagement == nil)
        #expect(try await eventually { records.rows.count == 5 })
        #expect(shown == ["On 1": "Contact", "On 2": "Supporter", "On 3": "Contact", "On 4": "Leader", "On 5": "Core"])
    }

    @Test func anotherKindsListDoesNotChange() async throws {
        try add("A", rank: 4)
        records.query.engagement = .atLeast(3)
        #expect(ladders.add("New one", to: orgs, above: nil) == nil)
        #expect(records.query.engagement == .atLeast(3))
        #expect(try await eventually { shown == ["A": "Leader"] })
        records.section = .kind(.org)
        records.query.engagement = .opposedAtLeast(-3)
        #expect(ladders.add("Newer", to: orgs, above: nil) == nil)
        #expect(records.query.engagement == .opposedAtLeast(-3))
        #expect(ladders.add("Skeptical", to: opposed, above: nil) == nil)
        #expect(records.query.engagement == .opposedAtLeast(-4))
    }

    /// Back would otherwise bring back a filter for the wrong level.
    @Test func placesDrewCameFromFollow() async throws {
        let org = try add("An org", .org, rank: 2)
        try add("A", rank: 4)
        records.query.engagement = .atLeast(4)
        #expect(try await eventually { records.rows.count == 1 })
        records.open(org)
        #expect(records.section == .kind(.org))
        #expect(ladders.add("New one", to: people, above: nil) == nil)
        records.goBack()
        #expect(records.section == .kind(.person) && records.query.engagement == .atLeast(5))
        #expect(try await eventually { shown == ["A": "Leader"] })
    }

    @Test func goingColdStaysOnItsLevel() async throws {
        let cold = { [test] in test.model.settings.goingCold.minimumRank }
        func name() -> String? { records.coldLevel?.name }
        #expect(cold() == 3 && name() == "Volunteer")
        #expect(ladders.add("New one", to: people, above: 1) == nil)
        #expect(cold() == 4 && name() == "Volunteer")
        #expect(test.defaults.integer(forKey: "goingColdLevel") == 4)
        #expect(ladders.add("Newer", to: people, above: 4) == nil)
        #expect(ladders.add("Skeptical", to: opposed, above: -1) == nil)
        #expect(cold() == 4 && name() == "Volunteer")
        func remove(_ name: String) throws {
            ladders.remove(LevelUse(level: try #require(records.levels[.person]?.first { $0.name == name }), count: 0), movingTo: nil)
        }
        try remove("Contact")
        #expect(cold() == 3 && name() == "Volunteer")
        // The next one up, and at the top, the top one.
        try remove("Volunteer")
        #expect(name() == "Newer")
        for next in ["Leader", "Core"] {
            try remove(name()!)
            #expect(name() == next)
        }
        try remove("Core")
        #expect(name() == "Supporter" && cold() == 2)
        #expect(records.goingCold == test.model.settings.goingCold)
    }

    @Test func theOpenGoingColdListFollows() async throws {
        try add("Never called", rank: 3)
        try add("Too new", rank: 2)
        records.section = .goingCold
        #expect(try await eventually { records.rows.map(\.name) == ["Never called"] })
        #expect(ladders.add("New one", to: people, above: nil) == nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(shown == ["Never called": "Volunteer"])
        #expect(!records.hasFilters)
    }

    /// It would put people on whatever has the old number now.
    @Test func oldUndoStepsAreGone() async throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        let id = try add("A", rank: nil)
        records.setEngagement(3, for: [id])
        #expect(undo.canUndo)
        // A new name doesn't move any numbers.
        ladders.type("Regular", for: try #require(records.levels[.person]?[2]))
        ladders.saveNames()
        #expect(undo.canUndo)
        #expect(ladders.add("New one", to: people, above: nil) == nil)
        #expect(!undo.canUndo && !undo.canRedo)
        records.setEngagement(1, for: [id])
        #expect(undo.canUndo)
        ladders.remove(LevelUse(level: try #require(records.levels[.person]?[1]), count: 0), movingTo: nil)
        #expect(!undo.canUndo)
    }

    /// Settings can be open beside it, and its list has the old numbers.
    @Test func theSetEngagementSheetCloses() throws {
        let id = try add("A", rank: 3)
        records.sheet = .setEngagement(ids: [id], .person)
        #expect(ladders.add("New one", to: people, above: nil) == nil)
        #expect(records.sheet == nil)
        records.sheet = .setStatus(ids: [id])
        #expect(ladders.add("Newer", to: people, above: nil) == nil)
        #expect(records.sheet == .setStatus(ids: [id]))
    }

    // MARK: Locking

    @Test func lockingSavesANameAndEmptiesTheTab() async throws {
        let window = try await tab()
        let ladders = ladders
        try window.type("Organizer")
        try await Task.sleep(for: .milliseconds(50))
        test.model.lock(.menu)
        #expect(ladders.uses.isEmpty && ladders.sheet == nil && ladders.problem == nil)
        #expect(try await eventually { window.views(NSTextField.self).isEmpty })
        #expect(ladders.add("Too late", to: people, above: nil) != nil)
        try await test.model.unlock()
        #expect(records.levels[.person]?.map(\.name) == ["Contact", "Supporter", "Volunteer", "Leader", "Organizer"])
        window.close()
    }

    @Test func lockingClosesItsSheets() async throws {
        try add("A", rank: 5)
        let window = try await tab()
        let ladders = ladders
        for ask in [{ ladders.askToAdd() }, { ladders.askToRemove(ladders.uses.first { $0.count == 1 }!) }] {
            #expect(try await eventually { ladders.uses.contains { $0.count == 1 } })
            ask()
            #expect(try await eventually { window.window.attachedSheet != nil })
            #expect(!test.model.canActFromMenus)
            ladders.sheet = nil
            #expect(try await eventually { window.window.attachedSheet == nil })
            #expect(test.model.canActFromMenus)
        }
        ladders.askToAdd()
        #expect(try await eventually { window.focus == "Like Organizer" })
        test.model.lock(.menu)
        #expect(ladders.sheet == nil)
        #expect(try await eventually { window.window.attachedSheet == nil })
        window.close()
    }

    @Test func itsSheetsAreHiddenFromScreenSharing() async throws {
        test.model.setHidesFromScreenSharing(true)
        try add("A", rank: 5)
        let window = try await tab()
        #expect(try await eventually { ladders.uses.contains { $0.count == 1 } })
        for ask in [{ ladders.askToAdd() }, { ladders.askToRemove(ladders.uses.first { $0.count == 1 }!) }] {
            ask()
            #expect(try await eventually { window.window.attachedSheet?.sharingType == NSWindow.SharingType.none })
            ladders.sheet = nil
            #expect(try await eventually { window.window.attachedSheet == nil })
        }
        window.close()
    }
}
