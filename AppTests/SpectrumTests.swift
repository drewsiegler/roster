import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Everyone's stance on one issue, side by side, with real mouse and key events.
@MainActor
struct SpectrumTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: TestWindow
    private let ada: String, ben: String, cleo: String, org: String
    private let rent: String

    private let undoManager = {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        return undoManager
    }()

    /// Ada and an org are allies, Ben is an opponent, Cleo is only linked to it, and Dan has nothing to do with it.
    init() async throws {
        vault = try TestVault()
        let vault = vault
        (ada, ben, cleo) = (try vault.records.create(.person, name: "Ada").id, try vault.records.create(.person, name: "Ben").id, try vault.records.create(.person, name: "Cleo").id)
        _ = try vault.records.create(.person, name: "Dan")
        org = try vault.records.create(.org, name: "Example Org").id
        rent = try vault.records.create(.issue, name: "Rent").id
        try vault.stances.set(.ally, on: rent, for: [ada, org], day: Self.day(-9))
        try vault.stances.set(.opponent, on: rent, for: [ben], day: Self.day(-9))
        try vault.link([cleo], .relatedTo, rent)
        records = RecordsModel(database: vault.database)
        records.undoManager = undoManager
        records.section = .kind(.issue)
        records.selection = [rent]
        window = TestWindow(SpectrumView(records: records).frame(width: 1000, height: 640))
        records.openSpectrum()
        _ = try await settled()
    }

    private static func day(_ offset: Int) -> String? { Timestamp.day(offset, after: Timestamp.day(from: .now)) }

    private func settled() async throws -> Bool {
        let isSettled = try await eventually { records.rowsSection == records.section && records.rowsQuery == records.query && window.shows("Ada") && window.shows("Cleo") }
        #expect(isSettled)
        return isSettled
    }

    /// Names by column, from what the screen says. Nil is Unknown.
    private var shown: [String: [String]] {
        let names = Set(records.rows.map(\.name))
        return Dictionary(grouping: names) { window.value($0) ?? "nowhere" }.mapValues { $0.sorted() }
    }

    /// What's stored, so it can't be only on screen.
    private func stored(_ id: String) throws -> StanceLevel? { try vault.stances.current(on: rent)[id] }

    /// A point in a column, under its chips.
    private func column(_ level: StanceLevel) throws -> CGPoint {
        let frame = try #require(window.frame(of: level.title + ","))
        return CGPoint(x: frame.midX, y: frame.minY + 30)
    }

    // MARK: Opening

    @Test func everyoneIsInTheirColumn() async throws {
        #expect(records.section == .spectrum(rent) && records.section.title == "Spectrum")
        #expect(try await eventually { shown == ["Ally": ["Ada", "Example Org"], "Opponent": ["Ben"], "Unknown": ["Cleo"]] })
        for text in ["Rent", "Active opponent, 0", "Opponent, 1", "Neutral, 0", "Ally, 2", "Active ally, 0", "Unknown, 1"] { #expect(window.shows(text), "\(text)") }
        #expect(!window.shows("Dan"))
        window.close()
    }

    @Test func backReturnsToTheList() async throws {
        #expect(records.selection.isEmpty)
        try window.click("Back")
        #expect(records.section == .kind(.issue) && records.selection == [rent])
        records.goForward()
        #expect(records.section == .spectrum(rent))
        // An issue that's gone has nowhere to go back to.
        records.goBack()
        try vault.records.archive([rent])
        try vault.records.deleteForever([rent])
        #expect(try await eventually { records.issues.isEmpty })
        records.goForward()
        #expect(records.section == .kind(.issue))
        window.close()
    }

    @Test func itClosesWhenTheIssueIsDeleted() async throws {
        try vault.records.archive([rent])
        try vault.records.deleteForever([rent])
        #expect(try await eventually { records.section == .kind(.issue) })
        window.close()
    }

    @Test func itOpensOnlyFromAnIssue() {
        records.section = .kind(.person)
        records.selection = [ada]
        #expect(!records.canOpenSpectrum)
        records.openSpectrum()
        #expect(records.section == .kind(.person))
        window.close()
    }

    // MARK: Choosing

    @Test func clickingShowsTheRecord() async throws {
        try await window.clickMouse(on: "Ada")
        #expect(try await eventually { records.selection == [ada] && records.detail?.name == "Ada" })
        try await window.clickMouse(on: "Ben", .command)
        #expect(try await eventually { records.selection == [ada, ben] })
        try await window.clickMouse(on: "Ada", .command)
        #expect(try await eventually { records.selection == [ben] })
        try await window.clickMouse(on: "Ada")
        try await window.clickMouse(on: "Example Org", .shift)
        #expect(try await eventually { records.selection == [ada, org] })
        // Across columns there's no range, so this starts again there.
        try await window.clickMouse(on: "Ben", .shift)
        #expect(try await eventually { records.selection == [ben] })
        window.close()
    }

    @Test func voiceOverHearsWhoAndWhere() async throws {
        #expect(window.value("Ada") == "Ally" && window.value("Cleo") == "Unknown")
        try window.click("Ada")
        #expect(records.selection == [ada])
        window.close()
    }

    // MARK: Dragging

    @Test func draggingRecordsAStanceForToday() async throws {
        let pasteboard = NSPasteboard(name: .drag), before = pasteboard.changeCount
        try await window.drag("Ada", to: column(.neutral))
        #expect(try stored(ada) == .neutral && stored(org) == .ally)
        // Right away, before the list has been read again.
        #expect(records.rows.first { $0.id == ada }?.stance == .neutral)
        let history = try vault.stances.history(of: ada)
        #expect(history.map(\.level) == [.neutral, .ally] && history.map(\.recordedOn) == [Self.day(0), Self.day(-9)])
        #expect(records.selection == [ada])
        #expect(try await eventually { shown["Neutral"] == ["Ada"] && shown["Ally"] == ["Example Org"] })
        // Nothing went to macOS's own drag and drop, which other apps can read.
        #expect(pasteboard.changeCount == before)

        #expect(undoManager.undoActionName == "Stance")
        undoManager.undo()
        #expect(try stored(ada) == .ally && vault.stances.history(of: ada).count == 1)
        #expect(records.rows.first { $0.id == ada }?.stance == .ally)
        undoManager.redo()
        #expect(try stored(ada) == .neutral)
        window.close()
    }

    @Test func draggingOneOfSeveralMovesThemAll() async throws {
        try await window.clickMouse(on: "Ada")
        try await window.clickMouse(on: "Cleo", .command)
        try await window.clickMouse(on: "Ben", .command)
        #expect(try await eventually { records.selection == [ada, ben, cleo] })
        try await window.drag("Ben", to: column(.activeAlly))
        #expect(try stored(ada) == .activeAlly && stored(ben) == .activeAlly && stored(cleo) == .activeAlly && stored(org) == .ally)
        #expect(records.selection == [ada, ben, cleo])
        undoManager.undo()
        #expect(try stored(ada) == .ally && stored(ben) == .opponent && stored(cleo) == nil)
        window.close()
    }

    /// Dragging someone who isn't chosen leaves the ones who are.
    @Test func draggingAnotherOneMovesOnlyThem() async throws {
        try await window.clickMouse(on: "Ada")
        try await window.drag("Ben", to: column(.neutral))
        #expect(try stored(ben) == .neutral && stored(ada) == .ally)
        #expect(records.selection == [ben])
        window.close()
    }

    @Test func someDropsDoNothing() async throws {
        let unknown = try #require(window.frame(of: "Unknown,"))
        for end in [try column(.ally), CGPoint(x: unknown.midX, y: unknown.midY), CGPoint(x: -50, y: 300), CGPoint(x: 500, y: 5000)] {
            try await window.drag("Ada", to: end)
            #expect(try vault.stances.history(of: ada).count == 1, "\(end)")
        }
        #expect(!undoManager.canUndo)
        window.close()
    }

    /// In a narrow window the last columns are out of sight, past the edge.
    @Test func aColumnOutOfSightGetsNothing() async throws {
        window.close()
        let narrow = TestWindow(SpectrumView(records: records).frame(width: 400, height: 640))
        #expect(try await eventually { narrow.shows("Ben") && narrow.frame(of: "Ally,").map { $0.minX < 380 && $0.maxX > 420 } == true })
        let ally = try #require(narrow.frame(of: "Ally,"))
        try await narrow.drag("Ben", to: CGPoint(x: 420, y: ally.midY))
        #expect(try stored(ben) == .opponent)
        try await narrow.drag("Ben", to: CGPoint(x: 380, y: ally.midY))
        #expect(try stored(ben) == .ally)
        narrow.close()
    }

    @Test func whatIsDraggedFollowsTheMouse() async throws {
        try await window.clickMouse(on: "Ada")
        try await window.clickMouse(on: "Ben", .command)
        try await window.startDragging("Ada", to: column(.neutral))
        #expect(try await eventually { window.shows("2 records") })
        // Esc stops it, and then letting go does nothing.
        try window.press(.escape)
        #expect(try await eventually { !window.shows("2 records") })
        try window.mouse(.leftMouseUp, at: column(.neutral))
        #expect(try stored(ada) == .ally && stored(ben) == .opponent)
        window.close()
    }

    @Test func lockingInTheMiddleOfADragStopsIt() async throws {
        try await window.startDragging("Ada", to: column(.neutral))
        records.close()
        try window.mouse(.leftMouseUp, at: CGPoint(x: 500, y: 400))
        #expect(try vault.stances.history(of: ada).count == 1)
        #expect(records.rows.isEmpty && records.selection.isEmpty)
        #expect(try await eventually { !window.shows("Ada") })
        window.close()
    }

    /// The sidebar and the detail column are around it, and nothing in them takes the mouse.
    @Test func itWorksInTheWholeWindow() async throws {
        window.close()
        let test = try TestApp(), records = try #require(test.model.records)
        let ids = try ["Ada", "Ben"].map { try records.records.create(.person, name: $0).id }, rent = try records.records.create(.issue, name: "Rent").id
        try records.stanceRepository.set(.ally, on: rent, for: ids)
        let whole = TestWindow(RecordsView(records: records).frame(width: 1300, height: 800).environment(test.model))
        records.section = .kind(.issue)
        #expect(try await eventually { records.rows.map(\.id) == [rent] })
        records.selection = [rent]
        records.openSpectrum()
        #expect(try await eventually { whole.shows("Ally, 2") && whole.shows("Ben") })
        try await whole.clickMouse(on: "Ada")
        #expect(try await eventually { records.detail?.name == "Ada" })
        try await whole.clickMouse(on: "Ben", .command)
        let end = try #require(whole.frame(of: "Neutral,"))
        try await whole.drag("Ben", to: CGPoint(x: end.midX, y: end.midY))
        #expect(try records.stanceRepository.current(on: rent) == [ids[0]: .neutral, ids[1]: .neutral])
        // Nothing here tells the model about undo. The window has to.
        let undo = try #require(whole.window.undoManager)
        #expect(undo.undoMenuItemTitle == "Undo Stance")
        undo.undo()
        #expect(try records.stanceRepository.current(on: rent) == [ids[0]: .ally, ids[1]: .ally])
        whole.close()
    }

    @Test func undoWorksOnBothSidesOfTheSpectrum() async throws {
        window.close()
        let test = try TestApp(), records = try #require(test.model.records)
        let ada = try records.records.create(.person, name: "Ada").id, rent = try records.records.create(.issue, name: "Rent").id
        try records.stanceRepository.set(.ally, on: rent, for: [ada])
        func open() -> TestWindow { TestWindow(RecordsView(records: records).frame(width: 1300, height: 800).environment(test.model)) }
        let first = open()
        #expect(try await eventually { records.rows.map(\.id) == [ada] && records.undoManager === first.window.undoManager })
        records.undoManager?.groupsByEvent = false
        records.selection = [ada]
        records.archiveTargets()
        records.section = .spectrum(rent)
        #expect(try await eventually { records.rowsSection == records.section })
        // What was done before it opened can still be undone in it, and after it.
        #expect(records.undoManager?.canUndo == true)
        records.section = .kind(.person)
        #expect(try await eventually { records.rowsSection == records.section })
        records.undoManager?.undo()
        #expect(try await eventually { records.rows.map(\.id) == [ada] })

        // A window that opens on the Spectrum never had a table in it.
        records.section = .spectrum(rent)
        first.close()
        let second = open()
        #expect(try await eventually { second.shows("Ally, 1") })
        records.undoManager?.groupsByEvent = false
        records.setStance(.neutral, on: rent, for: [ada])
        #expect(second.window.undoManager?.undoMenuItemTitle == "Undo Stance")
        second.close()
    }

    /// Return would ask about someone Drew didn't mean to choose.
    @Test func theSearchFieldKeepsItsKeys() async throws {
        records.selection = [ben]
        // The Spectrum takes the keyboard as it opens, and asks again for a moment.
        try await Task.sleep(for: .milliseconds(200))
        let field = try #require(window.views(NSTextField.self).first { $0.placeholderString == "Search" || $0.placeholderAttributedString?.string == "Search" })
        window.window.makeFirstResponder(field)
        try window.type("b")
        try await Task.sleep(for: .milliseconds(400))
        for key in [TestWindow.Key.down, .left, .right, .up, .enter] { try window.press(key) }
        #expect(records.selection == [ben] && records.sheet == nil)
        #expect(records.searchText == "b")
        window.close()
    }

    /// `WindowTitleTests` says why. A chip keeps its tooltip from screen readers, so this looks for what SwiftUI opens it with.
    @Test func noChipHasATooltip() async throws {
        try await Task.sleep(for: .milliseconds(500))
        #expect(!window.views(NSView.self).flatMap(\.trackingAreas).contains { area in area.owner.map { "\(type(of: $0))".contains("Tooltip") } ?? false })
        window.close()
    }

    // MARK: Staying in sight

    @Test func theCursorStaysInSight() async throws {
        window.close()
        let narrow = TestWindow(SpectrumView(records: records).frame(width: 340, height: 640))
        #expect(try await eventually { narrow.frame(of: "Ada").map { $0.minX > 340 } == true })
        #expect(try await eventually { narrow.window.firstResponder !== narrow.window })
        try narrow.press(.right)
        #expect(records.selection == [ben])
        try narrow.press(.right)
        #expect(records.selection == [ada])
        #expect(try await eventually { narrow.frame(of: "Ada").map { $0.minX >= 0 && $0.maxX <= 340 } == true })
        try narrow.press(.left)
        #expect(try await eventually { narrow.frame(of: "Ben").map { $0.minX >= 0 && $0.maxX <= 340 } == true })
        narrow.close()
    }

    /// Like ⌘K, a link or Back.
    @Test func whoeverIsOpenedComesIntoSight() async throws {
        let many = try (10..<70).map { try vault.records.create(.person, name: "Person \($0)").id }
        try vault.stances.set(.ally, on: rent, for: many)
        #expect(try await eventually { window.shows("Ally, 62") && window.shows("Person 10") })
        #expect(!window.shows("Person 69"))
        records.selection = [many[59]]
        func isInSight() -> Bool { window.frame(of: "Person 69").map { $0.minY > 160 && $0.maxY < 560 } == true }
        #expect(try await eventually(isInSight))
        // And again when Back comes to the Spectrum from somewhere else.
        records.open(try vault.records.create(.person, name: "Nobody").id)
        #expect(try await eventually { records.rowsSection == .kind(.person) && !window.shows("Person 69") })
        records.goBack()
        #expect(try await eventually { records.selection == [many[59]] && isInSight() })
        window.close()
    }

    // MARK: From the keyboard

    @Test func theKeyboardDoesAllOfIt() async throws {
        // The cursor is there from the start.
        try window.press(.right)
        #expect(records.selection == [ben])
        // Neutral is empty, so it's skipped.
        try window.press(.right)
        #expect(records.selection == [ada])
        try window.press(.shiftDown)
        #expect(records.selection == [ada, org])
        // Return asks where they stand on this issue, and nothing else has to be chosen.
        try window.press(.enter)
        guard case .setStance(let entry) = records.sheet else { throw Missing() }
        #expect(Set(entry.ids) == [ada, org] && entry.issueID == rent)
        entry.level = .activeAlly
        #expect(records.save(entry))
        records.sheet = nil
        #expect(try stored(ada) == .activeAlly && stored(org) == .activeAlly)
        #expect(try await eventually { shown["Active ally"] == ["Ada", "Example Org"] })
        // Down from the bottom goes to Unknown, and up comes back.
        try window.press(.down)
        try window.press(.down)
        #expect(records.selection == [cleo])
        try window.press(.up)
        #expect(records.selection == [org])
        try window.press(.left)
        #expect(records.selection == [ben])
        try window.press(.left)
        #expect(records.selection == [ben])
        try window.choose(#selector(NSResponder.selectAll(_:)))
        #expect(records.selection == [ada, ben, cleo, org])
        window.close()
    }

    private struct Missing: Error {}

    // MARK: Filters

    @Test func filtersFindPeopleOrgsAndTags() async throws {
        #expect(!records.canShowOnlyOverdue && !records.canIncludeArchived)
        records.query.kind = .org
        #expect(try await eventually { shown == ["Ally": ["Example Org"]] })
        #expect(records.filterCount == 1 && records.hasFilters)
        records.clearFilters()
        #expect(try await eventually { shown.values.joined().count == 4 })
        try vault.tags.add(["tenant"], to: [ben])
        #expect(try await eventually { !records.tags.isEmpty })
        records.query.tagID = records.tags[0].id
        #expect(try await eventually { shown == ["Opponent": ["Ben"]] })
        records.clearFilters()
        records.searchText = "cle"
        #expect(try await eventually { shown == ["Unknown": ["Cleo"]] })
        records.searchText = "nobody"
        #expect(try await eventually { records.rows.isEmpty && window.shows("No matches") })
        window.close()
    }

    /// Tab skips the menus in the filter bar.
    @Test func theFilterSheetHasThemToo() throws {
        records.askToFilter()
        guard case .filter(let entry) = records.sheet else { throw Missing() }
        #expect(records.filterColumns.map(\.name) == ["Kind"])
        #expect(entry.column == .kind && entry.rule == .everything)
        #expect(records.rules(for: .kind).map(\.name) == ["People and Orgs", "People", "Orgs"])
        entry.rule = .kind(.person)
        records.apply(entry)
        #expect(records.query.kind == .person)
        records.askToFilter()
        guard case .filter(let next) = records.sheet else { throw Missing() }
        #expect(next.rule == .kind(.person))
        next.rule = .everything
        records.apply(next)
        #expect(records.query.kind == nil && !records.hasFilters)
        window.close()
    }

    // MARK: Keeping up

    @Test func changesFromElsewhereShowUp() async throws {
        try vault.stances.set(.activeOpponent, on: rent, for: [cleo])
        #expect(try await eventually { shown["Active opponent"] == ["Cleo"] && window.shows("Unknown, 0") })
        try vault.records.archive([ben])
        #expect(try await eventually { shown["Opponent"] == nil })
        let other = try vault.records.create(.person, name: "ada").id
        _ = try vault.records.setText("other@example.org", of: .email, for: [other])
        try vault.stances.set(.neutral, on: rent, for: [other])
        #expect(try await eventually { window.shows("ada, other@example.org") })
        window.close()
    }

    @Test func aStanceFromTheMenuMovesEveryoneChosen() async throws {
        records.selection = [ada, org]
        #expect(try await eventually { records.targets.count == 2 })
        records.askForStance()
        guard case .setStance(let entry) = records.sheet else { throw Missing() }
        #expect(entry.issueID == rent)
        window.close()
    }

    /// With 1,000 people it opens in under half a second.
    @Test func aThousandPeopleOpenQuickly() async throws {
        let ids = try (0..<1000).map { try vault.records.create(.person, name: "Sample \($0)").id }
        for (index, level) in StanceLevel.allCases.enumerated() {
            try vault.stances.set(level, on: rent, for: ids.enumerated().filter { $0.offset % 5 == index }.map(\.element))
        }
        records.goBack()
        #expect(try await eventually { records.rowsSection == .kind(.issue) })
        let start = ContinuousClock.now
        records.openSpectrum()
        while records.rowsSection != .spectrum(rent) || records.rows.count != 1004 { try await Task.sleep(for: .milliseconds(1)) }
        window.window.contentView?.layoutSubtreeIfNeeded()
        window.window.displayIfNeeded()
        let took = ContinuousClock.now - start
        print("SPEED Spectrum of 1,000: \(took)")
        #expect(took < .milliseconds(500))
        window.close()
    }
}
