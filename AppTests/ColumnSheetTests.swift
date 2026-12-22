import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// New Column…, Edit Columns… and Settings → Columns, with the keyboard.
@MainActor
struct ColumnSheetTests {
    private let test: TestApp
    private var records: RecordsModel { test.model.records! }

    init() throws {
        test = try TestApp()
        try test.add("Alpha")
        try test.add("Beta")
    }

    private func mainWindow() async throws -> TestWindow {
        let window = TestWindow(RecordsView(records: records).frame(width: 1100, height: 600).environment(test.model))
        #expect(try await eventually { records.rows.count == 2 })
        return window
    }

    private func pause() async throws { try await Task.sleep(for: .milliseconds(80)) }

    private func names(_ kind: RecordKind = .person) -> [String] { records.fields(of: kind).map(\.name) }

    private func add(_ name: String, _ type: FieldType = .text, choices: [String] = []) throws -> CustomField {
        let draft = ColumnDraft(kind: .person)
        draft.name = name
        draft.type = type
        if type.hasChoices { draft.choices = choices.map { .init(name: $0) } }
        #expect(records.save(draft))
        return try #require(records.field(draft.id))
    }

    private func set(_ field: CustomField, _ value: String) throws {
        records.setValue(value, of: field, for: [try #require(records.rows.first?.id)])
    }

    // MARK: New Column

    @Test func aChoiceColumnIsMadeWithTheKeyboard() async throws {
        let window = try await mainWindow()
        records.askForNewColumn()
        #expect(try await eventually { window.window.attachedSheet != nil && window.focus == "Like Neighborhood" })
        try window.type("Neighborhood")
        try await pause()
        try window.press(.tab)
        try await pause()
        // From Text to Choice.
        try window.press(letter: "c")
        try await pause()
        try window.press(letter: "c")
        guard case .newColumn(let draft) = records.sheet else { Issue.record("No sheet"); return }
        #expect(try await eventually { draft.type == .choice }, "\(draft.type)")
        #expect(try await eventually { window.shows("Add Choice") })
        try await pause()
        try window.press(.commandN)
        #expect(try await eventually { window.focus == "Like Downtown" && draft.choices.count == 2 }, "\(window.focus ?? "nothing") \(draft.choices.count) \(draft.cursorRequests)")
        for name in ["North", "South"] {
            try window.type(name)
            try await pause()
            let count = draft.choices.count
            try window.press(.enter)
            #expect(try await eventually { draft.choices.count == count + 1 && draft.currentChoice == draft.choices.last?.id })
            try await pause()
        }
        // Return on an empty one is done.
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.fields(of: .person).first?.choices.map(\.name) == ["North", "South"])
        #expect(records.layout.columns.last?.isVisible == true)
        #expect(try await eventually { draft.name == "" && draft.choices.isEmpty })
        window.close()
    }

    /// It goes last, which is usually past the edge of the window.
    @Test func theTableScrollsToANewColumn() async throws {
        let window = TestWindow(RecordTable(records: records).frame(width: 500, height: 300))
        #expect(try await eventually { window.views(RecordTableView.self).first?.numberOfRows == 2 })
        let table = try #require(window.views(RecordTableView.self).first)
        #expect(table.visibleRect.minX == 0 && table.visibleRect.width < table.frame.width)
        let hours = try add("Hours", .number)
        func isInSight() -> Bool {
            let column = table.column(withIdentifier: .init(ColumnID.custom(hours.id).rawValue))
            return column >= 0 && table.visibleRect.intersects(table.rect(ofColumn: column)) && table.visibleRect.maxX >= table.rect(ofColumn: column).maxX
        }
        #expect(try await eventually(isInSight), "\(table.visibleRect) \(table.frame)")
        // Only once.
        table.scrollColumnToVisible(0)
        records.setValue("3", of: hours, for: [records.rows[0].id])
        #expect(try await eventually { records.values[hours.id]?.count == 1 })
        try await pause()
        #expect(!isInSight())
        window.close()
    }

    @Test func whatIsWrongShowsInTheSheet() async throws {
        let window = try await mainWindow()
        records.askForNewColumn()
        #expect(try await eventually { window.focus == "Like Neighborhood" })
        try window.type("Email")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { window.shows("People already have a column with that name. Choose a different one.") })
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(names() == [])
        window.close()
    }

    // MARK: Edit Columns

    @Test func columnsAreEditedWithTheKeyboard() async throws {
        let size = try add("Size", .choice, choices: ["Small", "Large"])
        let hours = try add("Hours", .number)
        let window = try await mainWindow()
        try set(size, size.choices[0].id)
        records.askToEditColumns()
        guard case .editColumns(let columns) = records.sheet else { Issue.record("No sheet"); return }
        #expect(try await eventually { window.shows("Edit Columns") && columns.selection == size.id })
        try await pause()
        // Rename it.
        try window.press(.enter)
        #expect(try await eventually { window.focus == "Like Neighborhood" })
        try await pause()
        try window.type("Shirt")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { names() == ["Shirt", "Hours"] && columns.question == nil })
        try await pause()
        // Move it down and hide it.
        try window.press(.moveDown)
        #expect(names() == ["Hours", "Shirt"])
        #expect(records.isShown(records.field(size.id)!))
        try window.press(.space)
        #expect(try await eventually { !records.isShown(records.field(size.id)!) })
        // Delete it. Return is Cancel.
        try window.press(.delete)
        #expect(try await eventually { window.shows("Delete the column “Shirt”?") && window.shows("What’s in it for 1 person goes with it") })
        try window.press(.enter)
        #expect(try await eventually { columns.question == nil })
        #expect(names().count == 2)
        try await pause()
        try window.press(.delete)
        #expect(try await eventually { window.shows("Delete the column “Shirt”?") })
        try window.click("Delete Column")
        #expect(try await eventually { names() == ["Hours"] && columns.selection == hours.id })
        try await pause()
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        window.close()
    }

    @Test func removingAUsedChoiceAsksInTheSameSheet() async throws {
        let size = try add("Size", .choice, choices: ["Small", "Large"])
        let window = try await mainWindow()
        try set(size, size.choices[0].id)
        records.askToEditColumns()
        guard case .editColumns(let columns) = records.sheet else { Issue.record("No sheet"); return }
        #expect(try await eventually { columns.selection == size.id })
        columns.edit(records.fields[0])
        #expect(try await eventually { window.focus == "Like Neighborhood" })
        let draft = try #require(columns.draft)
        draft.currentChoice = size.choices[0].id
        draft.removeChoice()
        try await pause()
        try window.click("Save")
        #expect(try await eventually { window.shows("Remove “Small”?") && window.shows("1 person has it.") })
        try window.click("Cancel")
        #expect(try await eventually { window.shows("Edit Column") && draft.losing == nil })
        try await pause()
        try window.click("Save")
        #expect(try await eventually { window.shows("Remove “Small”?") })
        try window.click("Remove")
        #expect(try await eventually { columns.question == nil })
        #expect(records.fields[0].choices.map(\.name) == ["Large"])
        window.close()
    }

    @Test func lockingClosesBothSheets() async throws {
        _ = try add("Hours", .number)
        let window = TestWindow(VaultView().frame(width: 1100, height: 600).environment(test.model))
        #expect(try await eventually { records.rows.count == 2 })
        records.askToEditColumns()
        guard case .editColumns(let columns) = records.sheet else { Issue.record("No sheet"); return }
        #expect(try await eventually { columns.selection != nil })
        columns.edit(records.fields[0])
        #expect(try await eventually { window.window.attachedSheet?.attachedSheet != nil })
        let draft = try #require(columns.draft)
        test.model.lock(.menu)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(draft.name == "" && columns.question == nil)
        #expect(!window.shows("Hours"))
        window.close()
    }

    // MARK: Settings

    @Test func settingsHasEveryKindsColumns() async throws {
        let hours = try add("Hours", .number)
        // Another list is open in the window behind.
        records.section = .kind(.org)
        let window = TestWindow(ColumnSettingsView().frame(width: 580).environment(test.model))
        #expect(try await eventually { records.columnSettings.selection == hours.id })
        #expect(records.isShown(hours))
        try await pause()
        try window.press(.space)
        #expect(try await eventually { !records.isShown(hours) })
        #expect(test.model.canActFromMenus)
        try window.press(.commandN)
        #expect(try await eventually { window.focus == "Like Neighborhood" })
        // ⌘N in the menu would add a record in the window behind.
        #expect(!test.model.canActFromMenus)
        try window.type("Budget")
        try await pause()
        try window.press(.enter)
        #expect(try await eventually { names() == ["Hours", "Budget"] && records.columnSettings.selection == records.fields(of: .person)[1].id })
        records.columnSettings.kind = .org
        #expect(try await eventually { window.shows("No columns of your own yet") })
        test.model.lock(.menu)
        #expect(try await eventually { !window.shows("Columns for") })
        window.close()
    }
}
