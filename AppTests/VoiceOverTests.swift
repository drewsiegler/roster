import Foundation
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Every control says what it is to a screen reader, on every screen.
@MainActor
struct VoiceOverTests {
    /// Opens each sheet the way the menu bar does, with sample records that have something of everything.
    @Test func everyControlInEverySheetHasAName() async throws {
        let app = try TestApp()
        let records = try #require(app.model.records)
        await records.generateSampleRecords(count: 300)
        await records.addSampleColumns()
        await records.addSampleStances()
        #expect(try await eventually { records.rows.count > 20 })
        let window = TestWindow(RecordsView(records: records).environment(app.model).frame(width: 1300, height: 800))
        defer { window.close() }
        let one = Set(records.rows.prefix(1).map(\.id)), two = Set(records.rows.prefix(2).map(\.id))

        typealias Opening = (String, Set<String>, @MainActor () -> Void)
        let sheets: [Opening] = [
            ("New Record", one, { records.sheet = .newRecord }),
            ("Log Interaction", one, { records.askToLog() }),
            ("Set Follow-up", one, { records.askForFollowUp() }),
            ("Add Tags", one, { records.askForTags() }),
            ("Link to", one, { records.askToLink() }),
            ("Edit Links", one, { records.askToEditLinks() }),
            ("Edit Activity", one, { records.askToEditActivity() }),
            ("Set Engagement", one, { records.askForEngagement() }),
            ("Set Stance", one, { records.askForStance() }),
            ("Edit Stances", one, { records.askToEditStances() }),
            ("Merge", two, { records.askToMerge() }),
            ("Find Duplicates", one, { records.askToFindDuplicates() }),
            ("New Column", one, { records.askForNewColumn() }),
            ("Edit Columns", one, { records.askToEditColumns() }),
            ("Sort", one, { records.askToSort() }),
            ("Filter", one, { records.askToFilter() }),
            ("Jump to Record", one, { records.askToJump() }),
            ("Export List", one, { records.askToExportList() }),
            ("Export vCards", one, { records.askToExportCards() }),
            ("Export Everything", one, { records.askToExportEverything() }),
        ]
        var nameless: [String] = window.namelessControls.map { "Main window: \($0)" }
        for kind in RecordKind.allCases {
            records.section = .kind(kind)
            #expect(try await eventually { records.rows.first?.kind == kind })
            records.selection = Set(records.rows.prefix(1).map(\.id))
            #expect(try await eventually { window.texts.contains("Notes") })
            try await Task.sleep(for: .milliseconds(150))
            nameless += window.namelessControls.map { "\(kind): \($0)" }
        }
        records.section = .kind(.person)
        #expect(try await eventually { records.rows.first?.kind == .person })
        var unopened: [String] = []
        for (title, selection, open) in sheets {
            records.selection = selection
            open()
            guard try await eventually({ records.sheet != nil && window.window.attachedSheet != nil }) else { unopened.append(title); records.sheet = nil; continue }
            try await Task.sleep(for: .milliseconds(150))
            nameless += window.namelessControls.map { "\(title): \($0)" }
            records.sheet = nil
            #expect(try await eventually { window.window.attachedSheet == nil })
        }
        #expect(unopened.isEmpty, "Didn’t open: \(unopened.joined(separator: ", "))")
        #expect(nameless.isEmpty, "\(nameless.joined(separator: "\n"))")
    }

    @Test func everyControlInSettingsHasAName() async throws {
        let app = try TestApp()
        let tabs: [(String, AnyView)] = [
            ("Security", AnyView(SecuritySettingsView())), ("Lists", AnyView(ListSettingsView())), ("Columns", AnyView(ColumnSettingsView())),
            ("Ladders", AnyView(LadderSettingsView())), ("Link Types", AnyView(LinkTypeSettingsView())), ("Obsidian", AnyView(ObsidianSettingsView())),
            ("Backups", AnyView(BackupSettingsView())),
        ]
        var nameless: [String] = []
        for (title, view) in tabs {
            let window = TestWindow(view.environment(app.model).frame(width: 580, height: 600))
            #expect(try await eventually { !window.texts.isEmpty })
            // The lists fill in after the tab shows.
            try await Task.sleep(for: .milliseconds(300))
            nameless += window.namelessControls.map { "\(title): \($0)" }
            window.close()
        }
        #expect(nameless.isEmpty, "\(nameless.joined(separator: "\n"))")
    }

    @Test func everyControlBeforeUnlockingHasAName() async throws {
        let new = try TestApp(isSetUp: false), app = try TestApp()
        app.model.lock(.menu)
        var nameless: [String] = []
        for (title, view) in [
            ("Welcome", AnyView(OnboardingView().environment(new.model))),
            ("Lock", AnyView(LockScreenView().environment(app.model))),
            ("Recovery", AnyView(RecoveryEntryView(onCancel: {}).environment(app.model))),
        ] {
            let window = TestWindow(view.frame(width: 640, height: 480))
            #expect(try await eventually { !window.texts.isEmpty })
            nameless += window.namelessControls.map { "\(title): \($0)" }
            window.close()
        }
        #expect(nameless.isEmpty, "\(nameless.joined(separator: "\n"))")
    }

    // MARK: The detail column

    @Test func theDetailColumnSaysEachThingOnce() async throws {
        let app = try TestApp()
        let records = try #require(app.model.records)
        let person = try records.records.create(.person, name: "Test Person")
        let window = TestWindow(RecordsView(records: records).environment(app.model).frame(width: 1300, height: 800))
        defer { window.close() }
        #expect(try await eventually { records.rows.count == 1 })
        records.addTags("Sample Food, Sample Rent", to: [person.id])
        records.selection = [person.id]
        #expect(try await eventually { window.texts.contains("Notes") })
        #expect(window.value("Name") == "Test Person")
        #expect(!window.texts.contains("Name, Name"))
        #expect(window.value("Tags") == "Sample Food, Sample Rent")

        records.section = .kind(.event)
        _ = try records.records.create(.event, name: "Test Event")
        #expect(try await eventually { records.rows.first?.kind == .event })
        records.selection = Set(records.rows.map(\.id))
        #expect(try await eventually { window.texts.contains("Suggested categories") }, "\(window.texts)")
    }

    // MARK: Colors

    /// In a table they're only grayer than the rest.
    @Test func anArchivedRowSaysSo() async throws {
        let app = try TestApp()
        let records = try #require(app.model.records)
        try app.add("Test Active")
        let archived = try records.records.create(.person, name: "Test Archived One")
        _ = try records.records.archive([archived.id])
        let window = TestWindow(RecordsView(records: records).environment(app.model).frame(width: 1100, height: 600))
        defer { window.close() }
        #expect(try await eventually { records.rows.count == 1 && window.texts.contains("Test Active") })
        #expect(!window.texts.contains("Archived"))

        records.includesArchived = true
        #expect(try await eventually { window.texts.contains("Test Archived One") })
        #expect(try await eventually { window.texts.filter { $0 == "Archived" }.count == 1 })
        let name = try #require(window.texts.firstIndex(of: "Test Archived One"))
        #expect(window.texts[name + 1] == "Archived")
    }

    @Test func anOpposingLevelSaysSo() {
        let wary = EngagementLevel(kind: .org, rank: -1, name: "Wary"), friendly = EngagementLevel(kind: .org, rank: 1, name: "Friendly")
        for (level, expected) in [(wary, "Engagement: Wary, adversarial"), (friendly, "Engagement: Friendly")] {
            let window = TestWindow(EngagementChip(level: level).frame(width: 200, height: 60))
            #expect(window.texts.contains(expected), "\(window.texts)")
            window.close()
        }
    }

    /// With Differentiate Without Color on, red isn't enough. The chip says the word, so it gets wider.
    @Test func anOpposingLevelIsNotOnlyRed() {
        func width(_ level: EngagementLevel, withoutColor: Bool) -> CGFloat {
            NSHostingView(rootView: EngagementChip(level: level).environment(\._accessibilityDifferentiateWithoutColor, withoutColor)).fittingSize.width
        }
        let wary = EngagementLevel(kind: .org, rank: -1, name: "Wary"), friendly = EngagementLevel(kind: .org, rank: 1, name: "Friendly")
        #expect(width(wary, withoutColor: true) > width(wary, withoutColor: false) + 40)
        #expect(width(friendly, withoutColor: true) == width(friendly, withoutColor: false))
    }
}
