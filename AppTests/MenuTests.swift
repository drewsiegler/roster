import AppKit
import Testing
@testable import Roster

/// Looks at the menu bar of the running app, which is locked during tests.
@MainActor
struct MenuTests {
    private func items(_ menu: String) async throws -> [NSMenuItem] {
        #expect(try await eventually { NSApp.mainMenu?.item(withTitle: menu)?.submenu?.items.isEmpty == false })
        let submenu = try #require(NSApp.mainMenu?.item(withTitle: menu)?.submenu)
        submenu.delegate?.menuNeedsUpdate?(submenu)
        submenu.update()
        return submenu.items
    }

    private func shortcut(_ title: String, in items: [NSMenuItem]) -> String? {
        guard let item = items.first(where: { $0.title == title }) else { return nil }
        let modifiers = item.keyEquivalentModifierMask
        return (modifiers.contains(.shift) ? "⇧" : "") + (modifiers.contains(.command) ? "⌘" : "") + item.keyEquivalent.uppercased()
    }

    @Test func everyActionHasAMenuItem() async throws {
        let file = try await items("File")
        #expect(shortcut("New Record", in: file) == "⌘N")
        #expect(shortcut("New Record of Any Kind…", in: file) == "⇧⌘N")
        #expect(file.contains { $0.title == "New" && $0.submenu != nil })
        #expect(file.contains { $0.title == "Import CSV…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Import vCards…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Log an Email…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Export List as CSV…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Export vCards…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Export Everything as JSON…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Export Encrypted Backup…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Restore from Backup…" && !$0.isEnabled })
        #expect(file.contains { $0.title == "Back Up Now" && !$0.isEnabled })
        let view = try await items("View")
        let kinds = ["People", "Orgs", "Campaigns", "Events", "Places", "Issues"]
        #expect(kinds.map { shortcut($0, in: view) } == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6"])
        for list in ["Follow-ups", "Going Cold", "Recently Touched", "Archive", "Spectrum"] { #expect(view.contains { $0.title == list }, "\(list)") }
        #expect(shortcut("Back", in: view) == "⌘[" && shortcut("Forward", in: view) == "⌘]")
        #expect(shortcut("Jump to Record…", in: view) == "⌘K")
        for filter in ["Sort…", "Filter…", "Overdue Follow-up", "Include Archived"] { #expect(view.contains { $0.title == filter }, "\(filter)") }
        #expect(view.contains { $0.title == "Columns" && $0.submenu != nil })
        let edit = try await items("Edit")
        #expect(shortcut("Find Records", in: edit) == "⌘F")
        #expect(edit.contains { $0.title == "Clear Filters" })
        let records = try await items("Records")
        #expect(records.filter { !$0.isSeparatorItem }.map(\.title)
            == ["Log Interaction…", "Set Follow-up…", "Follow-up Done", "Write Email…", "Open in Maps", "Add Tags…", "Link to…", "Edit Links…", "Link Note…", "Edit Linked Notes…", "Edit Activity…", "Set Engagement…", "Set Stance…", "Edit Stances…", "Set Status…", "Set Dates…", "Merge…", "Find Duplicates…", "Archive", "Restore", "Delete Forever…", "New Column…", "Edit Columns…", "Rename Tag…", "Delete Tag…"])
        #expect(shortcut("Log Interaction…", in: records) == "⌘L")
        #expect(shortcut("Archive", in: records) == "⌘\u{8}")
    }

    /// With nothing to archive, ⌘⌫ has to reach the text field Drew is typing in.
    @Test func aMenuItemThatIsOffLeavesItsShortcutAlone() async throws {
        let archive = try #require(try await items("Records").first { $0.title == "Archive" })
        #expect(!archive.isEnabled)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
            characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51))
        #expect(NSApp.mainMenu?.performKeyEquivalent(with: event) == false)
    }

    @Test func recordMenusAreOffWhileLocked() async throws {
        let titles = ["New Record", "New Record of Any Kind…", "People", "Issues", "Archive", "Spectrum"]
        for item in try await items("Records") where !item.isSeparatorItem { #expect(!item.isEnabled, "\(item.title)") }
        let found = try await (items("File") + items("View")).filter { titles.contains($0.title) }
        #expect(found.count == titles.count)
        for item in found { #expect(!item.isEnabled, "\(item.title)") }
    }
}
