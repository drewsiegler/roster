import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

@MainActor
struct FilterBarTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: NSWindow

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    init() async throws {
        vault = try TestVault()
        for name in ["Alpha", "Beta"] { _ = try vault.records.create(.person, name: name) }
        records = RecordsModel(database: vault.database)
        window = KeyWindow(contentViewController: NSHostingController(rootView: RecordListView(records: records).frame(width: 900, height: 400)))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        let records = records
        #expect(try await eventually { records.rows.count == 2 })
    }

    private func searchField() throws -> NSTextField {
        func find(_ view: NSView?) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { field } else { view?.subviews.lazy.compactMap(find).first }
        }
        return try #require(find(window.contentView))
    }

    @Test func findingTypingAndEsc() async throws {
        let field = try searchField()
        #expect(field.currentEditor() == nil)
        records.searchRequests += 1
        #expect(try await eventually { field.currentEditor() != nil })
        let editor = try #require(field.currentEditor() as? NSTextView)
        for character in "bet" { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
        #expect(records.searchText == "bet")
        #expect(try await eventually { records.rows.map(\.name) == ["Beta"] })
        editor.doCommand(by: #selector(NSResponder.cancelOperation))
        #expect(try await eventually { records.searchText == "" && records.rows.count == 2 })
        window.close()
    }

    /// Arrow keys and Return should work as soon as Roster unlocks.
    @Test func theTableStartsWithTheKeyboard() async throws {
        #expect(try await eventually { window.firstResponder is RecordTableView })
        try await Task.sleep(for: .milliseconds(300))
        #expect(window.firstResponder is RecordTableView)
        window.close()
    }

    /// In a narrow window the filters are in a menu, which says how many are on.
    @Test func filtersAreCounted() {
        #expect(records.filterCount == 0)
        records.searchText = "a"
        #expect(records.filterCount == 0)
        records.query.engagement = .atLeast(2)
        records.query.scope = .includingArchived
        #expect(records.filterCount == 2)
        window.close()
    }

    @Test func orgsCanBeFilteredByOpposition() async throws {
        func names(adversarial: Bool) -> [String] { records.engagementFilters(adversarial: adversarial).map(\.name) }
        #expect(names(adversarial: false) == ["Contact", "Supporter", "Volunteer", "Leader", "Core"].map { "\($0) or above" })
        #expect(names(adversarial: true).isEmpty)
        // M5's acceptance test: from Partner to Adversary in one step, and then the filter finds it.
        let ids = try ["Alpha Org", "Beta Org"].map { try vault.records.create(.org, name: $0).id }
        _ = try vault.records.setEngagement(3, for: ids)
        records.section = .kind(.org)
        #expect(try await eventually { records.rows.count == 2 })
        #expect(names(adversarial: false) == ["Aware", "Friendly", "Partner", "Coalition member", "Core partner"].map { "\($0) or above" })
        // Mildest first, like the other ladder.
        let opposed = records.engagementFilters(adversarial: true)
        #expect(opposed.map(\.name) == ["Wary", "Unfriendly", "Adversary", "Opposing coalition", "Lead adversary"].map { "\($0) or stronger" })
        records.query.engagement = opposed.first { $0.name == "Adversary or stronger" }?.filter
        #expect(try await eventually { records.rows.isEmpty })
        #expect(records.filterCount == 1 && records.hidesMatches)
        records.setEngagement(-3, for: [ids[1]])
        #expect(try await eventually { records.rows.map(\.name) == ["Beta Org"] })
        records.query.engagement = .atLeast(1)
        #expect(try await eventually { records.rows.map(\.name) == ["Alpha Org"] })
        records.clearFilters()
        #expect(try await eventually { records.rows.count == 2 })
        #expect(records.filterCount == 0)
        // Lists that mix kinds have no ladder to filter by.
        records.section = .recent
        #expect(names(adversarial: false).isEmpty && names(adversarial: true).isEmpty)
        window.close()
    }

    /// What Drew searches for can be as private as a record.
    @Test func theSearchFieldKeepsTypingInsideRoster() async throws {
        records.searchRequests += 1
        let field = try searchField()
        #expect(try await eventually { field.currentEditor() != nil })
        let editor = try #require(field.currentEditor() as? NSTextView)
        #expect(!editor.isAutomaticSpellingCorrectionEnabled)
        #expect(!editor.isContinuousSpellCheckingEnabled)
        #expect(editor.writingToolsBehavior == .none)
        window.close()
    }
}
