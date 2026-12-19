import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// The ways macOS offers to send selected text somewhere else. These rely on what the running app has set up.
@MainActor
struct TextMenuTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: NSWindow

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    init() async throws {
        vault = try TestVault()
        let record = try vault.records.create(.person, name: "Sample")
        _ = try vault.records.setNotes("Sample words", for: record.id)
        let records = RecordsModel(database: vault.database)
        self.records = records
        window = KeyWindow(contentViewController: NSHostingController(rootView: HStack {
            RecordTable(records: records).frame(width: 500, height: 900)
            DetailView(records: records).frame(width: 340, height: 900)
        }))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        #expect(try await eventually { records.rows.count == 1 })
        records.selection = [record.id]
        let window = window
        #expect(try await eventually { Self.views(NSTextView.self, in: window.contentView).contains { !$0.isFieldEditor } })
    }

    private static func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
        guard let view else { return [] }
        return ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    private var notes: NSTextView? { Self.views(NSTextView.self, in: window.contentView).first { !$0.isFieldEditor } }

    private func table() throws -> RecordTableController {
        try #require(Self.views(RecordTableView.self, in: window.contentView).first?.delegate as? RecordTableController)
    }

    /// Puts the cursor in the notes, then a field, then a cell, with everything in it selected.
    private func forEachEditor(_ check: (String, NSTextView) throws -> Void) async throws {
        let notes = try #require(notes)
        let field = try #require(Self.views(NSTextField.self, in: window.contentView).first {
            $0.isEditable && !($0 is NSTokenField) && !$0.isDescendant(of: (try? table().table) ?? NSView())
        })
        let places: [(String, () throws -> Void)] = [
            ("notes", { window.makeFirstResponder(notes) }),
            ("field", { window.makeFirstResponder(field) }),
            ("cell", { try table().open(row: 0, column: try table().table.column(withIdentifier: .init("name"))) })
        ]
        for (name, open) in places {
            try open()
            // macOS does this after every event, like the click that brings Drew here.
            NSApp.updateWindows()
            let text = try #require(window.firstResponder as? NSTextView, "\(name)")
            text.insertText("Sample", replacementRange: NSRange(location: 0, length: 0))
            text.selectAll(nil)
            try check(name, text)
        }
        window.close()
    }

    /// What macOS posts when a menu opens, without opening one on Drew's screen.
    private func opened(_ menu: NSMenu) { NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu) }

    private func rightClick(_ text: NSTextView) throws -> NSMenu {
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: text.convert(NSPoint(x: 8, y: 8), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        return try #require(text.menu(for: event))
    }

    private func actions(_ menu: NSMenu) -> [String] { menu.items.map { $0.action.map(NSStringFromSelector) ?? "none" } }

    @Test func textOffersOnlyCutCopyAndPaste() async throws {
        try await forEachEditor { name, text in
            let menu = try rightClick(text)
            #expect(menu.items.count > 4, "\(name)")
            opened(menu)
            #expect(Array(actions(menu).prefix(3)) == ["cut:", "copy:", "paste:"], "\(name)")
            #expect(Set(actions(menu)).isSubset(of: ["cut:", "copy:", "paste:", "pasteAsPlainText:"]), "\(name)")
            #expect(!menu.allowsContextMenuPlugIns, "\(name)")
        }
    }

    @Test func otherMenusAreUnchanged() async throws {
        let menu = NSMenu()
        try table().fill(menu, clicking: 0)
        let titles = menu.items.map(\.title)
        opened(menu)
        #expect(menu.items.map(\.title) == titles && titles.contains("Add Tags…"))

        let edit = try #require(NSApp.mainMenu?.item(withTitle: "Edit")?.submenu)
        opened(edit)
        opened(try #require(NSApp.mainMenu))
        #expect(actions(edit).contains("undo:") && actions(edit).contains("selectAll:"))
        window.close()
    }

    @Test func thereIsNoServicesMenu() async throws {
        func titles(_ menu: NSMenu?) -> [String] { (menu?.items ?? []).flatMap { [$0.title] + titles($0.submenu) } }
        #expect(try await eventually { titles(NSApp.mainMenu).contains("Lock Roster") })
        #expect(!titles(NSApp.mainMenu).contains("Services"))
        window.close()
    }

    /// A Service can have a keyboard shortcut, so taking its menu away isn't enough.
    @Test func servicesCannotHaveSelectedText() async throws {
        // Text views answer only to this old name for plain text, not to `.string`.
        let type = NSPasteboard.PasteboardType("NSStringPboardType")
        try await forEachEditor { name, text in
            #expect(text.validRequestor(forSendType: type, returnType: nil) == nil, "\(name)")
            #expect(text.validRequestor(forSendType: type, returnType: type) == nil, "\(name)")
        }
    }

    /// Look Up shows what macOS finds about a word, and some of that comes from the internet.
    @Test func forceClickDoesNotLookWordsUp() async throws {
        let kind: AnyClass = try #require(NSClassFromString("NSImmediateActionGestureRecognizer"))
        func looksUp(_ text: NSTextView) -> Bool { text.gestureRecognizers.contains { $0.isKind(of: kind) && $0.isEnabled } }
        // The first click can be the Force Click, before Roster has heard that there's anything to quiet.
        #expect(!looksUp(try #require(notes)))
        let field = NSTextField(string: "Sample")
        window.contentView?.addSubview(field)
        field.selectText(nil)
        #expect(!looksUp(try #require(field.currentEditor() as? NSTextView)))
        #expect(!looksUp(NSTextView()))
        try await forEachEditor { name, text in #expect(!looksUp(text), "\(name)") }
    }

    /// Control-Command-D and the Look Up menu item get there without a Force Click.
    @Test func noOtherWayLooksWordsUp() async throws {
        let word = NSAttributedString(string: "Sample")
        let point = NSPoint(x: 8, y: 8)
        func click(_ view: NSView) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        let ways: [(String, (NSView) throws -> Void)] = [
            ("shortcut", { $0.quickLook(with: try click($0)) }),
            ("word", { $0.showDefinition(for: word, at: point) }),
            ("selection", { $0.showDefinition(for: word, range: NSRange(location: 0, length: 6), options: [:]) { _ in point } }),
        ]
        let notes = try #require(notes)
        let content = try #require(window.contentView)
        for (place, view) in [("notes", notes as NSView), ("window", content)] {
            window.makeFirstResponder(notes)
            for (way, lookUp) in ways {
                try lookUp(view)
                // The panel takes a moment to open.
                for _ in 0..<40 where panels.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
                #expect(panels.isEmpty, "\(way) in the \(place)")
                for panel in panels { panel.close() }
            }
        }
        window.close()
    }

    /// What Look Up opens: a popover, and a highlight over the word.
    private var panels: [NSWindow] {
        NSApp.windows.filter { window in
            let name = "\(type(of: window))"
            return window.isVisible && (name.contains("Popover") || name.contains("TextFinderOverlay"))
        }
    }
}
