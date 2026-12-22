import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Making, showing, arranging and deleting Drew's own columns.
@MainActor
struct ColumnTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        for name in ["Alpha", "Beta", "Gamma"] { _ = try vault.records.create(.person, name: name) }
        records = RecordsModel(database: vault.database)
        records.undoManager = undoManager
    }

    private let undoManager = {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        return undoManager
    }()

    private var shown: [String] { records.layout.columns.filter(\.isVisible).map { records.title(of: $0.id) } }

    private func id(_ name: String) throws -> String { try #require(try vault.records.rows(RecordQuery()).first { $0.name == name }?.id) }

    /// Makes a column the way the sheet does.
    @discardableResult
    private func make(_ name: String, _ type: FieldType = .text, _ kind: RecordKind = .person, choices: [String] = []) throws -> CustomField {
        let draft = ColumnDraft(kind: kind)
        draft.name = name
        draft.type = type
        for (index, choice) in choices.enumerated() {
            if index > 0 { draft.addChoice() }
            draft.choices[index].name = choice
        }
        #expect(records.save(draft), "\(draft.complaint ?? "")")
        return try #require(records.fields(of: kind).first { $0.name == name })
    }

    // MARK: Making

    @Test func aNewColumnShowsAtTheEnd() throws {
        let before = shown
        let place = try make("Neighborhood", .choice, choices: ["North", "South"])
        #expect(shown == before + ["Neighborhood"])
        #expect(place.choices.map(\.name) == ["North", "South"])
        // Other kinds don't have it.
        records.section = .kind(.org)
        #expect(!shown.contains("Neighborhood"))
        // One for a list that isn't open shows there too.
        try make("Years", .number)
        records.section = .kind(.person)
        #expect(shown == before + ["Neighborhood", "Years"])
        records.section = .archive
        #expect(!shown.contains("Years"))
    }

    @Test func whatIsWrongWithAColumnIsSaid() throws {
        let draft = ColumnDraft(kind: .person)
        #expect(!records.save(draft))
        #expect(draft.complaint == "A column needs a name.")
        draft.name = "email"
        #expect(draft.complaint == nil)
        #expect(!records.save(draft))
        #expect(draft.complaint == "People already have a column with that name. Choose a different one.")
        draft.name = "Color"
        draft.type = .choice
        #expect(draft.choices.count == 1)
        #expect(!records.save(draft))
        #expect(draft.complaint == "Add at least one choice.")
        draft.choices[0].name = "Red"
        draft.addChoice()
        draft.choices[1].name = "RED"
        #expect(!records.save(draft))
        #expect(draft.complaint == "Two choices have the same name. Change one of them.")
        draft.choices[1].name = ""
        #expect(records.save(draft))
        #expect(records.fields(of: .person).map(\.choices.count) == [1])
        #expect(records.problem == nil)
    }

    @Test func choicesAreAddedMovedAndRemoved() {
        let draft = ColumnDraft(kind: .person)
        draft.type = .multiChoice
        draft.choices[0].name = "A"
        let b = draft.addChoice()
        draft.choices[1].name = "B"
        // Under the one with the cursor.
        draft.currentChoice = draft.choices[0].id
        draft.addChoice()
        draft.choices[1].name = "C"
        #expect(draft.choices.map(\.name) == ["A", "C", "B"])
        draft.currentChoice = b
        draft.moveChoice(by: 1)
        #expect(draft.choices.map(\.name) == ["A", "C", "B"])
        draft.moveChoice(by: -1)
        #expect(draft.choices.map(\.name) == ["A", "B", "C"])
        draft.removeChoice()
        #expect(draft.choices.map(\.name) == ["A", "C"])
        #expect(draft.currentChoice == draft.choices[1].id)
        draft.removeChoice()
        #expect(draft.currentChoice == draft.choices[0].id)
        // There's always a line to type in.
        draft.removeChoice()
        #expect(draft.choices.map(\.name) == [""])
        #expect(draft.currentChoice == draft.choices[0].id)
    }

    // MARK: Changing

    @Test func renamingAColumnKeepsEverything() async throws {
        let size = try make("Size", .choice, choices: ["Small", "Large"])
        records.setValue(size.choices[0].id, of: size, for: [try id("Alpha")])
        let draft = ColumnDraft(size)
        #expect(draft.types == [.choice])
        draft.name = "Shirt"
        draft.choices[0].name = "S"
        #expect(records.save(draft))
        #expect(shown.last == "Shirt")
        #expect(try await eventually { try records.cellText(size, id("Alpha")) == "S" })
        #expect(ColumnDraft(try make("Note")).types == [.text, .longText])
    }

    @Test func removingAChoiceThatIsUsedAsksFirst() throws {
        let size = try make("Size", .choice, choices: ["Small", "Medium", "Large"])
        records.setValue(size.choices[0].id, of: size, for: [try id("Alpha"), try id("Beta")])
        let draft = ColumnDraft(size)
        // Nobody has this one.
        draft.currentChoice = size.choices[1].id
        draft.removeChoice()
        #expect(records.save(draft) && draft.losing == nil)
        let again = ColumnDraft(records.fields(of: .person)[0])
        again.currentChoice = size.choices[0].id
        again.removeChoice()
        #expect(!records.save(again))
        #expect(again.losing == .init(choices: ["Small"], count: 2))
        #expect(records.fields(of: .person)[0].choices.count == 2)
        #expect(records.save(again, losingChoices: true))
        #expect(records.fields(of: .person)[0].choices.map(\.name) == ["Large"])
        #expect(try vault.fields.countUsing(size.id) == 0)
        // Undo can't bring back a choice that's gone.
        undoManager.undo()
        #expect(records.problem == nil)
    }

    /// Settings can delete it while the main window is still changing it.
    @Test func savingAColumnThatIsGoneDoesNotBringItBack() throws {
        let size = try make("Size", .text)
        let draft = ColumnDraft(size)
        draft.name = "Height"
        records.deleteColumn(size.id)
        #expect(!records.save(draft))
        #expect(draft.complaint == "That column has changed. Close this and try again.")
        #expect(records.fields(of: .person).isEmpty)
    }

    @Test func deletingAColumnTakesItOutOfEverything() async throws {
        let hours = try make("Hours", .number), van = try make("Van", .checkbox)
        let alpha = try id("Alpha")
        records.selection = [alpha]
        records.setValue("3", of: hours, for: [alpha])
        records.setValue("1", of: van, for: [alpha])
        records.sort = RecordSort(column: .custom(hours.id))
        records.query.fieldFilters = [.isNotBlank(hours.id), .isNotBlank(van.id)]
        records.open(try id("Beta"))
        records.goBack()
        #expect(records.query.fieldFilters.count == 2)
        #expect(undoManager.canUndo)

        records.deleteColumn(hours.id)
        #expect(records.fields(of: .person) == [van])
        #expect(shown.last == "Van" && !shown.contains("Hours"))
        #expect(records.query.fieldFilters == [.isNotBlank(van.id)])
        #expect(records.sort == RecordSort())
        #expect(records.detailValues == [van.id: "1"])
        // What's in it points to a column that's gone.
        #expect(!undoManager.canUndo)
        #expect(try await eventually { records.rows.map(\.name) == ["Alpha"] && records.values == [van.id: [alpha: "1"]] })
        records.goForward()
        records.goBack()
        #expect(records.query.fieldFilters == [.isNotBlank(van.id)])
        #expect(records.problem == nil)
    }

    @Test func columnsKeepTheirPlaceInTheDetailColumn() throws {
        let a = try make("A"), b = try make("B")
        records.moveColumn(b.id, by: -1)
        #expect(records.fields(of: .person).map(\.name) == ["B", "A"])
        // The table has its own order.
        #expect(Array(shown.suffix(2)) == ["A", "B"])
        _ = a
    }

    // MARK: Showing

    @Test func onlyColumnsInSightAreRead() async throws {
        let hours = try make("Hours", .number), van = try make("Van", .checkbox)
        let alpha = try id("Alpha")
        records.setValue("3", of: hours, for: [alpha])
        records.setValue("1", of: van, for: [alpha])
        #expect(try await eventually { records.values == [hours.id: [alpha: "3"], van.id: [alpha: "1"]] })
        records.setColumn(.custom(hours.id), isVisible: false)
        #expect(try await eventually { records.values == [van.id: [alpha: "1"]] })
        records.section = .kind(.org)
        #expect(records.values.isEmpty)
        records.section = .kind(.person)
        #expect(try await eventually { records.values == [van.id: [alpha: "1"]] })
        records.setColumn(.custom(hours.id), isVisible: true)
        #expect(try await eventually { records.values.count == 2 })
    }

    @Test func widthOrderAndSortAreRemembered() async throws {
        let hours = try make("Hours", .number)
        var columns = records.layout.columns
        columns.insert(columns.removeLast(), at: 1)
        columns[1].width = 77
        records.arrange(columns)
        records.sort = RecordSort(column: .custom(hours.id), ascending: false)
        records.close()
        let reopened = RecordsModel(database: try vault.reopenedDatabase())
        #expect(reopened.layout.columns[1] == .init(id: .custom(hours.id), width: 77, isVisible: true))
        #expect(reopened.sort == RecordSort(column: .custom(hours.id), ascending: false))
        #expect(reopened.fields == [hours])
    }

    @Test func lockingLetsGoOfEverything() throws {
        let place = try make("Place", .choice, choices: ["North"])
        records.selection = [try id("Alpha")]
        records.setValue(place.choices[0].id, of: place, for: [try id("Alpha")])
        records.askForNewColumn()
        guard case .newColumn(let draft) = records.sheet else { Issue.record("No sheet"); return }
        draft.name = "Private"
        records.columnSettings.edit(place)
        let edited = records.columnSettings.draft
        records.close()
        #expect(records.fields.isEmpty && records.values.isEmpty && records.detailValues.isEmpty && records.sheet == nil)
        #expect(draft.name == "" && edited?.name == "" && edited?.choices.isEmpty == true)
        #expect(records.columnSettings.draft == nil && records.columnSettings.selection == nil)
    }
}
