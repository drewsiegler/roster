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
        let view = try await items("View")
        let kinds = ["People", "Orgs", "Campaigns", "Events", "Places", "Issues"]
        #expect(kinds.map { shortcut($0, in: view) } == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6"])
        #expect(view.contains { $0.title == "Archive" })
        #expect(view.contains { $0.title == "Columns" && $0.submenu != nil })
    }

    @Test func recordMenusAreOffWhileLocked() async throws {
        let titles = ["New Record", "New Record of Any Kind…", "People", "Issues", "Archive"]
        let found = try await (items("File") + items("View")).filter { titles.contains($0.title) }
        #expect(found.count == titles.count)
        for item in found { #expect(!item.isEnabled, "\(item.title)") }
    }
}
