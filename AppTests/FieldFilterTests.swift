import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Filter…: choosing a column and what it should have.
@MainActor
struct FieldFilterTests {
    private let test: TestApp
    private var records: RecordsModel { test.model.records! }
    private let place: CustomField, hours: CustomField, van: CustomField

    /// Ada is downtown with 3 hours, Ben is in the north with a van, and Cleo has nothing.
    init() throws {
        test = try TestApp()
        let records = test.model.records!
        func make(_ name: String, _ type: FieldType, _ kind: RecordKind = .person, _ choices: [String] = []) throws -> CustomField {
            let draft = ColumnDraft(kind: kind)
            draft.name = name
            draft.type = type
            draft.choices = choices.map { .init(name: $0) }
            #expect(records.save(draft))
            return try #require(records.field(draft.id))
        }
        place = try make("Place", .choice, .person, ["Downtown", "North", "South"])
        hours = try make("Hours", .number)
        van = try make("Van", .checkbox)
        _ = try make("Budget", .number, .org)
        let ids = try ["Ada", "Ben", "Cleo"].map { try records.records.create(.person, name: $0).id }
        records.setValue(place.choices[0].id, of: place, for: [ids[0]])
        records.setValue(place.choices[1].id, of: place, for: [ids[1]])
        records.setValue("3", of: hours, for: [ids[0]])
        records.setValue("1", of: van, for: [ids[1]])
        _ = try records.records.setEngagement(3, for: [ids[0]])
    }

    private func shows(_ names: String...) async throws -> Bool {
        try await eventually { records.rowsQuery == records.query && records.rows.map(\.name) == names }
    }

    private func ask() throws -> FilterEntry {
        records.askToFilter()
        guard case .filter(let entry) = records.sheet else { throw CancellationError() }
        return entry
    }

    private func filter(_ field: CustomField, _ rule: FilterEntry.Rule, _ chosen: Int...) throws {
        let entry = try ask()
        entry.column = .custom(field.id)
        entry.rule = rule
        entry.chosen = Set(chosen.map { field.choices[$0].id })
        records.apply(entry)
        records.sheet = nil
    }

    // MARK: Filtering

    @Test func eachTypeOffersWhatFitsIt() throws {
        let entry = try ask()
        #expect(records.filterColumns.map(\.name) == ["Engagement", "Place", "Hours", "Van"])
        #expect(entry.column == .custom(place.id))
        #expect(entry.rule == .isAny && entry.chosen == [])
        func names() -> [String] { records.rules(for: entry.column).map(\.name) }
        #expect(names() == ["Any of these", "Blank", "Not blank", "Everything"])
        entry.column = .custom(hours.id)
        #expect(names() == ["Everything", "Blank", "Not blank"] && entry.rule == .everything)
        entry.column = .custom(van.id)
        #expect(names() == ["Everything", "Checked", "Not checked"])
        entry.column = .engagement
        #expect(names().first == "Any Engagement" && names().contains("Volunteer or above"))
        records.sheet = nil
        records.section = .kind(.org)
        #expect(records.filterColumns.map(\.name) == ["Engagement", "Budget"])
        // These mix kinds, so they have nobody's columns.
        records.section = .archive
        #expect(records.filterColumns.isEmpty && !records.canFilter)
    }

    @Test func filtersAddUp() async throws {
        try filter(place, .isAny, 0, 1)
        #expect(try await shows("Ada", "Ben"))
        #expect(records.filterCount == 1 && records.hasFilters && records.hidesMatches)
        try filter(van, .isNotBlank)
        #expect(try await shows("Ben"))
        #expect(records.chips.map(\.text) == ["Place: Downtown or North", "Van: checked"])
        #expect(records.filterCount == 2)
        // A column has one filter, and the sheet opens with it.
        let entry = try ask()
        entry.column = .custom(van.id)
        #expect(entry.rule == .isNotBlank)
        entry.rule = .isBlank
        records.apply(entry)
        #expect(try await shows("Ada"))
        #expect(records.chips.map(\.text) == ["Place: Downtown or North", "Van: not checked"])
        records.removeFilter(.custom(place.id))
        #expect(try await shows("Ada", "Cleo"))
        records.clearFilters()
        #expect(try await shows("Ada", "Ben", "Cleo"))
        #expect(!records.hasFilters && records.chips.isEmpty)
    }

    @Test func blankAndEverything() async throws {
        try filter(hours, .isBlank)
        #expect(try await shows("Ben", "Cleo"))
        #expect(records.chips.map(\.text) == ["Hours: blank"])
        try filter(hours, .isNotBlank)
        #expect(try await shows("Ada"))
        try filter(hours, .everything)
        #expect(records.query.fieldFilters == [])
        // No choice at all is the same as everything.
        try filter(place, .isAny)
        #expect(records.query.fieldFilters == [])
    }

    @Test func engagementAndTagsAreThereToo() async throws {
        let ada = try #require(try records.records.rows(RecordQuery()).first { $0.name == "Ada" })
        records.addTags("canvasser", to: [ada.id])
        #expect(try await eventually { records.tags.count == 1 })
        #expect(records.filterColumns.map(\.name).prefix(2) == ["Engagement", "Tag"])
        let entry = try ask()
        entry.column = .engagement
        entry.rule = .engagement(.atLeast(3))
        records.apply(entry)
        #expect(records.query.engagement == .atLeast(3))
        entry.column = .tag
        #expect(records.rules(for: .tag).map(\.name) == ["Any Tag", "canvasser"])
        entry.rule = .tag(records.tags[0].id)
        records.apply(entry)
        #expect(records.query.tagID == records.tags[0].id && records.query.engagement == .atLeast(3))
        #expect(try await shows("Ada"))
        entry.rule = .everything
        records.apply(entry)
        #expect(records.query.tagID == nil)
    }

    // MARK: Going places

    @Test func anotherListDoesNotKeepThemAndBackBringsThemBack() async throws {
        try filter(place, .isAny, 1)
        #expect(try await shows("Ben"))
        let org = try records.records.create(.org, name: "Sample Org").id
        records.open(org)
        #expect(records.section == .kind(.org) && records.query.fieldFilters == [])
        records.goBack()
        #expect(records.query.fieldFilters == [.isAny(place.id, of: [place.choices[1].id])])
        #expect(try await shows("Ben"))
        records.section = .kind(.org)
        records.section = .kind(.person)
        #expect(records.query.fieldFilters == [])
    }

    /// Back would open an empty list, with nothing to say why.
    @Test func backDoesNotBringBackAFilterForSomethingThatIsGone() async throws {
        try filter(hours, .isNotBlank)
        #expect(try await shows("Ada"))
        records.open(try records.records.create(.org, name: "Sample Org").id)
        records.deleteColumn(hours.id)
        records.goBack()
        #expect(records.section == .kind(.person) && records.query.fieldFilters == [])
        #expect(try await shows("Ada", "Ben", "Cleo"))
    }

    @Test func aFilterForSomethingThatIsGoneComesOff() async throws {
        try filter(place, .isAny, 0, 1)
        try filter(hours, .isNotBlank)
        let entry = try ask()
        let draft = ColumnDraft(place)
        draft.currentChoice = place.choices[0].id
        draft.removeChoice()
        #expect(records.save(draft, losingChoices: true))
        // The sheet was offering that choice.
        #expect(records.sheet == nil)
        #expect(records.query.fieldFilters == [.isAny(place.id, of: [place.choices[1].id]), .isNotBlank(hours.id)])
        records.deleteColumn(hours.id)
        #expect(records.chips.map(\.text) == ["Place: North"])
        #expect(try await shows("Ben"))
        // Too late.
        entry.column = .custom(hours.id)
        entry.rule = .isBlank
        records.apply(entry)
        #expect(records.query.fieldFilters.count == 1)
    }

    @Test func aFilteredRecordStaysOpenWhileItIsEdited() async throws {
        try filter(place, .isAny, 0)
        #expect(try await shows("Ada"))
        records.selection = [records.rows[0].id]
        records.setValue(nil, of: place, for: [records.rows[0].id])
        #expect(try await eventually { records.rows.isEmpty })
        #expect(records.detail?.name == "Ada")
    }

    // MARK: The window

    @Test func filteringWithTheKeyboard() async throws {
        let window = TestWindow(RecordsView(records: records).frame(width: 1100, height: 600).environment(test.model))
        #expect(try await shows("Ada", "Ben", "Cleo"))
        func pause() async throws { try await Task.sleep(for: .milliseconds(80)) }
        let entry = try ask()
        #expect(try await eventually { window.window.attachedSheet != nil && window.shows("Downtown") })
        try await pause()
        // From the column to the rule to the first choice.
        try window.press(.tab)
        try await pause()
        try window.press(.tab)
        try await pause()
        try window.press(.space)
        #expect(try await eventually { entry.chosen == [place.choices[0].id] }, "\(String(describing: window.front.firstResponder)) \(entry.chosen)")
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await shows("Ada"))
        #expect(try await eventually { window.shows("Place: Downtown") })
        try window.click("Remove Filter: Place: Downtown")
        #expect(try await shows("Ada", "Ben", "Cleo"))
        #expect(try await eventually { !window.shows("Place: Downtown") })
        window.close()
    }

    @Test func lockingLetsGoOfTheSheet() throws {
        records.query.searchText = "somebody"
        let entry = try ask()
        entry.chosen = [place.choices[0].id]
        test.model.lock(.menu)
        #expect(entry.chosen.isEmpty && entry.query == RecordQuery())
    }
}
