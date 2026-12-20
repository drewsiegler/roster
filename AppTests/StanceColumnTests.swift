import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Stances in the table and in its filters.
@MainActor
struct StanceColumnTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: TestWindow
    private let people: [String]
    private let rent: String, transit: String

    /// Ada is an active ally on rent, Ben is an opponent, and nobody knows about Cleo.
    init() async throws {
        vault = try TestVault()
        let vault = vault
        people = try ["Ada", "Ben", "Cleo"].map { try vault.records.create(.person, name: $0).id }
        (rent, transit) = (try vault.records.create(.issue, name: "Rent").id, try vault.records.create(.issue, name: "Transit").id)
        try vault.stances.set(.activeAlly, on: rent, for: [people[0]])
        try vault.stances.set(.opponent, on: rent, for: [people[1]])
        records = RecordsModel(database: vault.database)
        window = TestWindow(RecordTable(records: records).frame(width: 1600, height: 300))
        _ = try await loaded()
    }

    private func loaded() async throws -> Bool {
        let isLoaded = try await eventually { window.views(RecordTableView.self).first?.numberOfRows == 3 }
        #expect(isLoaded)
        return isLoaded
    }

    private var controller: RecordTableController {
        get throws { try #require(window.views(RecordTableView.self).first?.delegate as? RecordTableController) }
    }

    private func column(_ issue: String) throws -> Int { try controller.table.column(withIdentifier: .init(ColumnID.stance(issue).rawValue)) }

    /// What the cells of a column show, once the table has what the model has.
    private func cells(_ issue: String) async throws -> [String] {
        let controller = try controller
        #expect(try await eventually { controller.content.stances == records.stanceLevels && controller.content.rows == records.rows })
        return try controller.content.rows.indices.map {
            (controller.table.view(atColumn: try column(issue), row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue ?? ""
        }
    }

    private func show(_ issue: String) async throws {
        records.setColumn(.stance(issue), isVisible: true)
        #expect(try await eventually { try column(issue) >= 0 && records.stanceLevels[issue] != nil })
    }

    private func showsRows(_ names: String...) async throws -> Bool {
        try await eventually { records.rowsQuery == records.query && records.rows.map(\.name) == names }
    }

    // MARK: The column

    @Test func aColumnShowsWhereEveryoneStands() async throws {
        #expect(!records.layout.columns.contains { $0.id == .stance(rent) })
        try await show(rent)
        #expect(try controller.table.tableColumns[column(rent)].title == "Stance: Rent")
        #expect(records.title(of: .stance(rent)) == "Stance: Rent")
        #expect(try await cells(rent) == ["Active ally", "Opponent", ""])
        try vault.stances.set(.neutral, on: rent, for: [people[2]])
        #expect(try await eventually { records.stanceLevels[rent]?[people[2]] == .neutral })
        #expect(try await cells(rent) == ["Active ally", "Opponent", "Neutral"])
        records.setColumn(.stance(rent), isVisible: false)
        #expect(try await eventually { try column(rent) == -1 && records.stanceLevels.isEmpty })
        #expect(!records.layout.columns.contains { $0.id == .stance(rent) })
        window.close()
    }

    @Test func sortingPutsUnknownLast() async throws {
        try await show(rent)
        records.sort = RecordSort(column: .stance(rent))
        #expect(try await showsRows("Ben", "Ada", "Cleo"))
        records.sort = RecordSort(column: .stance(rent), ascending: false)
        #expect(try await showsRows("Ada", "Ben", "Cleo"))
        // Without its column there's no header to click.
        records.setColumn(.stance(rent), isVisible: false)
        #expect(records.sort == RecordSort())
        window.close()
    }

    @Test func aDoubleClickOpensTheFive() async throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        try await show(rent)
        let controller = try controller
        var opened: (titles: [String], current: String?) = ([], nil)
        controller.openMenu = { menu, current, _ in
            opened = (menu.items.map(\.title), current?.title)
            _ = menu.items[2].target?.perform(menu.items[2].action)
        }
        controller.open(row: 1, column: try column(rent))
        #expect(opened.titles == ["Active ally", "Ally", "Neutral", "Opponent", "Active opponent"] && opened.current == "Opponent")
        // It shows right away, before the column has been read again.
        #expect(records.stanceLevels[rent]?[people[1]] == .neutral)
        #expect(try vault.stances.history(of: people[1]).map(\.level) == [.neutral, .opponent])
        #expect(try vault.stances.history(of: people[1])[0].recordedOn == Timestamp.day(from: .now))
        undo.undo()
        #expect(try vault.stances.current(on: rent)[people[1]] == .opponent)
        window.close()
    }

    @Test func theLayoutRemembersIt() async throws {
        try await show(rent)
        records.section = .kind(.org)
        #expect(!records.layout.columns.contains { $0.id == .stance(rent) })
        records.section = .kind(.person)
        #expect(records.layout.columns.last == .init(id: .stance(rent), width: 130, isVisible: true))
        // Lists that mix kinds don't have them.
        records.section = .recent
        records.setColumn(.stance(rent), isVisible: true)
        #expect(!records.layout.columns.contains { $0.id == .stance(rent) })
        window.close()
    }

    /// Its name can change, and it can go away.
    @Test func theColumnFollowsItsIssue() async throws {
        try await show(rent)
        records.sort = RecordSort(column: .stance(rent))
        let entry = FilterEntry(column: .stance, query: records.query, fields: [], issues: records.issues)
        entry.issueID = rent
        entry.levels = [.opponent]
        records.apply(entry)
        #expect(try await showsRows("Ben"))
        _ = try vault.records.setText("Rent Control", of: .name, for: [rent])
        #expect(try await eventually { try controller.table.tableColumns[column(rent)].title == "Stance: Rent Control" })
        #expect(records.chips.map(\.text) == ["Stance: Rent Control: Opponent"])
        records.open(people[1])
        _ = try vault.records.archive([rent])
        #expect(try await eventually { records.issues.first { $0.id == rent }?.isArchived == true })
        #expect(records.query.stanceFilters.count == 1)
        records.section = .kind(.org)
        records.goBack()
        try vault.records.deleteForever([rent])
        #expect(try await eventually { records.query.stanceFilters.isEmpty && !records.layout.columns.contains { $0.id == .stance(rent) } })
        #expect(records.sort == RecordSort())
        #expect(try await showsRows("Ada", "Ben", "Cleo"))
        #expect(records.history.back.allSatisfy { $0.query.stanceFilters.isEmpty })
        window.close()
    }

    // MARK: Choosing columns

    @Test func theHeaderMenuOffersEveryIssue() async throws {
        _ = try vault.records.archive([transit])
        #expect(try await eventually { records.issues.first { $0.id == transit }?.isArchived == true })
        let controller = try controller
        #expect(try await eventually { controller.content.issues == records.issues })
        let menu = NSMenu()
        controller.fillHeaderMenu(menu)
        let offered = try #require(menu.items.first { $0.title == "Stance on an Issue" }?.submenu)
        #expect(offered.items.map(\.title) == ["Rent"] && offered.items[0].state == .off)
        _ = offered.items[0].target?.perform(offered.items[0].action)
        #expect(records.layout.columns.last?.id == .stance(rent))
        #expect(try await eventually { try column(rent) >= 0 })
        controller.fillHeaderMenu(menu)
        #expect(menu.items.first { $0.title == "Stance on an Issue" }?.submenu?.items[0].state == .on)
        #expect(menu.items.contains { $0.title == "Stance: Rent" && $0.state == .on })
        window.close()
    }

    @Test func editColumnsPicksThemWithTheKeyboard() async throws {
        let hours = try vault.addColumn("Hours", .number)
        records.fieldsChanged()
        let columns = ColumnsModel(kind: .person)
        let sheet = TestWindow(EditColumnsView(records: records, columns: columns))
        #expect(try await eventually { columns.selection == hours.id })
        try await Task.sleep(for: .milliseconds(80))
        try sheet.press(.down)
        #expect(try await eventually { columns.selection == rent })
        // It isn't one of Drew's, so it can only be shown and hidden.
        #expect(try await eventually { !sheet.isEnabled("Edit…") && !sheet.isEnabled("Delete…") && !sheet.isEnabled("Move Up") })
        try sheet.press(.space)
        #expect(try await eventually { records.isShown(.stance(rent), in: .person) })
        try sheet.press(.delete)
        #expect(columns.question == nil)
        columns.kind = .org
        #expect(try await eventually { columns.selection == rent })
        try sheet.press(.space)
        #expect(records.isShown(.stance(rent), in: .org) && records.isShown(.stance(rent), in: .person))
        // Places don't stand anywhere.
        columns.kind = .place
        #expect(try await eventually { columns.selection == nil })
        sheet.close()
        window.close()
    }

    // MARK: Filtering

    @Test func filterByStanceWithTheKeyboard() async throws {
        #expect(records.filterColumns.map(\.name).contains("Stance"))
        records.askToFilter()
        guard case .filter(let entry) = records.sheet else { Issue.record("No sheet"); return }
        #expect(entry.column == .stance && entry.rule == .isAny && entry.issueID == rent)
        let sheet = TestWindow(FilterView(records: records, entry: entry))
        #expect(try await eventually { sheet.shows("Issue") && sheet.shows("Active opponent") && sheet.shows("Unknown") })
        try await Task.sleep(for: .milliseconds(80))
        // Column, Issue, Show, and then the first box.
        for _ in 0..<3 {
            try sheet.press(.tab)
            try await Task.sleep(for: .milliseconds(50))
        }
        try sheet.press(.space)
        #expect(try await eventually { entry.levels == [.activeAlly] })
        for _ in 0..<5 { try sheet.press(.tab) }
        try await Task.sleep(for: .milliseconds(50))
        try sheet.press(.space)
        #expect(try await eventually { entry.includesUnknown })
        try sheet.press(.enter)
        #expect(try await showsRows("Ada", "Cleo"))
        #expect(records.chips.map(\.text) == ["Stance: Rent: Active ally or Unknown"] && records.filterCount == 1 && records.hidesMatches)
        sheet.close()
        window.close()
    }

    @Test func eachIssueHasItsOwnFilter() async throws {
        func filter(_ issue: String, _ levels: Set<StanceLevel>, unknown: Bool = false, _ rule: FilterEntry.Rule = .isAny) {
            let entry = FilterEntry(column: .stance, query: records.query, fields: [], issues: records.issues)
            entry.issueID = issue
            entry.rule = rule
            (entry.levels, entry.includesUnknown) = (levels, unknown)
            records.apply(entry)
        }
        filter(rent, [.opponent, .activeAlly])
        filter(transit, [], unknown: true)
        #expect(try await showsRows("Ada", "Ben"))
        #expect(records.chips.count == 2)
        // Choosing the issue again shows what it has now.
        let entry = FilterEntry(column: .stance, query: records.query, fields: [], issues: records.issues)
        entry.issueID = rent
        #expect(entry.levels == [.opponent, .activeAlly] && !entry.includesUnknown)
        entry.issueID = transit
        #expect(entry.levels.isEmpty && entry.includesUnknown)
        filter(rent, [.opponent])
        #expect(try await showsRows("Ben"))
        records.removeFilter(.stance(rent))
        filter(transit, [], .everything)
        #expect(records.query.stanceFilters.isEmpty && !records.hasFilters)
        // Nothing ticked is no filter.
        filter(rent, [])
        #expect(!records.hasFilters)
        records.section = .kind(.event)
        #expect(!records.filterColumns.contains { $0.column == .stance })
        window.close()
    }

    @Test func theRightClickMenuSetsAStance() async throws {
        let controller = try controller
        let menu = NSMenu()
        controller.fill(menu, clicking: 0)
        let item = try #require(menu.items.first { $0.title == "Set Stance…" })
        _ = item.target?.perform(item.action)
        guard case .setStance(let entry) = records.sheet else { Issue.record("No sheet"); return }
        #expect(entry.ids == [people[0]])
        window.close()
    }

    /// The menu bar can't be hidden from a screen share.
    @Test func theMenuBarHasNoIssueNames() async throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        try await show(rent)
        records.setStance(.ally, on: rent, for: people)
        #expect(undo.undoActionName == "Stance")
        // The Columns menu has only Roster's own.
        #expect(!records.layout.columns.compactMap(\.id.field).isEmpty && ColumnID.stance(rent).field == nil)
        window.close()
    }
}
