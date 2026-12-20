import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Drew's columns in the detail column, with the keyboard.
@MainActor
struct ColumnDetailTests {
    private let vault: TestVault
    private var fields: [FieldType: CustomField] = [:]
    private let records: RecordsModel
    private let window: TestWindow
    private let id: String

    init() async throws {
        vault = try TestVault()
        id = try vault.records.create(.person, name: "Sample").id
        for type in FieldType.allCases {
            fields[type] = try vault.addColumn("My \(type)", type, choices: type.hasChoices ? ["North", "East"] : [])
        }
        _ = try vault.addColumn("For orgs", .text, .org)
        records = RecordsModel(database: vault.database)
        records.undoManager = undoManager
        window = TestWindow(DetailView(records: records).frame(width: 340, height: 1500))
        records.selection = [id]
        #expect(try await eventually { window.shows("My url") })
        // The names come first, and what's typed in comes a moment later.
        #expect(try await eventually { typed.count == Self.types.count })
    }

    private let undoManager = {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        return undoManager
    }()

    private func saved(_ type: FieldType) throws -> String? { try vault.fields.values(ofRecord: id)[fields[type]!.id] }

    private static let types = FieldType.allCases.filter { $0.isTypedInPlace || $0 == .longText || $0 == .date }

    /// The form doesn't name them. Drew's are the last ones, in their order.
    private var typed: [NSTextField] {
        window.views(NSTextField.self).filter { $0.isEditable && !($0 is NSTokenField) }.suffix(Self.types.count)
    }

    private func field(_ type: FieldType) throws -> NSTextField {
        try #require(zip(Self.types, typed).first { $0.0 == type }?.1)
    }

    @Test func everyColumnOfTheKindIsThere() {
        for type in FieldType.allCases { #expect(window.shows("My \(type)"), "\(type)") }
        #expect(!window.shows("For orgs"))
        window.close()
    }

    @Test func typingSavesOnReturnAndOnLeaving() async throws {
        for (type, typed, stored) in [
            (FieldType.text, "Al", "Al"), (.number, "7", "7"), (.date, TypedDate.text(Timestamp.date(fromDay: "2026-03-04")!, isDay: true), "2026-03-04"),
            (.url, "example.org", "example.org"), (.longText, "A story", "A story"),
        ] {
            window.window.makeFirstResponder(try field(type))
            try window.type(typed)
            try await Task.sleep(for: .milliseconds(50))
            try window.press(.tab)
            #expect(try await eventually { try saved(type) == stored }, "\(type)")
        }
        #expect(records.problem == nil)
        window.close()
    }

    @Test func checkboxesAndChoicesSaveAsTheyChange() async throws {
        try window.click("My checkbox")
        #expect(try await eventually { try saved(.checkbox) == "1" })
        try window.click("East")
        #expect(try await eventually { try fields[.multiChoice]!.text(saved(.multiChoice)) == "East" })
        try window.click("North")
        #expect(try await eventually { try fields[.multiChoice]!.text(saved(.multiChoice)) == "North, East" })
        undoManager.undo()
        undoManager.undo()
        #expect(try saved(.multiChoice) == nil && saved(.checkbox) == "1")
        #expect(undoManager.undoMenuItemTitle == "Undo Column Change")
        window.close()
    }

    /// Goes down the whole column with Tab, changing what the keyboard can change.
    @Test func everythingWorksWithTheKeyboard() async throws {
        window.window.makeFirstResponder(try field(.number))
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.tab)
        #expect(window.front.firstResponder is NSTextView)
        // From the date to the checkbox, past the calendar button, which macOS skips.
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.space)
        #expect(try await eventually { try saved(.checkbox) == "1" }, "\(String(describing: window.front.firstResponder))")
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.down)
        #expect(try await eventually { try saved(.choice) == fields[.choice]!.choices[0].id })
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(80))
        try window.press(.space)
        #expect(try await eventually { try fields[.multiChoice]!.text(saved(.multiChoice)) == "North" })
        window.close()
    }
}
