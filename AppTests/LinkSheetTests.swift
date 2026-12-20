import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Linking one record or many, the way Drew would do it with only the keyboard.
@MainActor
struct LinkSheetTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
                .background(WindowUndo(records: records))
        }
    }

    private func add(_ kind: RecordKind, _ names: String...) throws -> [String] {
        try names.map { try vault.records.create(kind, name: $0).id }
    }

    private func select(_ ids: [String], in section: RecordsModel.Section) async throws {
        records.section = section
        #expect(try await eventually { records.rowsSection == section && Set(ids).isSubset(of: records.rows.map(\.id)) })
        records.selection = Set(ids)
    }

    /// Opens the sheet and waits for the cursor.
    private func sheet() async throws -> TestWindow {
        let window = TestWindow(Host(records: records))
        records.askToLink()
        #expect(try await eventually { window.focus == "Name or email" })
        return window
    }

    /// Waits for the second step. The cursor is in the role, and the arrow keys choose a label from there.
    private func waitForLabels(in window: TestWindow) async throws {
        #expect(try await eventually { window.focus == "Role" }, "\(window.texts)")
    }

    private func shown(_ id: String) throws -> [String] { try vault.links.links(of: id).map { "\($0.label.text): \($0.other.name)" } }

    // MARK: With the keyboard

    @Test func typingAndTwoReturnsLinkARecord() async throws {
        let person = try add(.person, "Sample Person")[0]
        let orgs = try add(.org, "Other Org", "Tenants United")
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("ten")
        #expect(try await eventually { window.shows("Tenants United") })
        try window.press(.enter)
        try await waitForLabels(in: window)
        #expect(window.shows("Link “Sample Person” to “Tenants United”"))
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try shown(orgs[1]) == ["members: Sample Person"])
        // It shows right away, and the record is still open.
        #expect(records.links.map(\.other.name) == ["Tenants United"])
        window.close()
    }

    @Test func arrowsChooseTheRecordAndTheLabel() async throws {
        let person = try add(.person, "Sample Person")[0]
        _ = try add(.org, "Sample Org 1", "Sample Org 2", "Sample Org 3")
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("sample org")
        try window.press(.down)
        try window.press(.down)
        try window.press(.up)
        try window.press(.enter)
        try await waitForLabels(in: window)
        try window.press(.down)
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try shown(person) == ["works at: Sample Org 2"])
        window.close()
    }

    /// The acceptance test: twelve people become members of an org in one action.
    @Test func twelvePeopleAreLinkedAtOnce() async throws {
        let people = try (1...12).map { try add(.person, "Sample Person \($0)")[0] }
        let org = try add(.org, "Tenants United")[0]
        try await select(people, in: .kind(.person))
        let window = try await sheet()
        let undo = try #require(records.undoManager)
        undo.groupsByEvent = false
        #expect(window.shows("Link 12 Records to…"))
        try window.type("tu")
        try window.press(.enter)
        try await waitForLabels(in: window)
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try shown(org) == (1...12).map { "members: Sample Person \($0)" })
        #expect(records.selection == Set(people))
        #expect(undo.undoActionName == "Link")
        undo.undo()
        #expect(try shown(org).isEmpty)
        #expect(records.selection == Set(people))
        window.close()
    }

    @Test(arguments: RecordKind.allCases) func aNewRecordIsMadeOnTheWay(kind: RecordKind) async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("Brand New")
        #expect(try await eventually { window.shows("Create “Brand New” as a new") })
        // Nothing matches, and nothing is chosen until Drew chooses it.
        try window.press(.enter)
        #expect(window.focus == "Name or email")
        for _ in 0...RecordKind.allCases.firstIndex(of: kind)! { try window.press(.down) }
        try window.press(.enter)
        try await waitForLabels(in: window)
        #expect(window.shows("Link “Sample Person” to “Brand New”, a new \(kind.singular.lowercased())"))
        // Not until Drew presses Link.
        #expect(try vault.records.rows(RecordQuery()).count == 1)
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try vault.records.rows(RecordQuery(kind: kind)).map(\.name).contains("Brand New"))
        #expect(try vault.links.links(of: person).map(\.other.name) == ["Brand New"])
        window.close()
    }

    @Test func escapeLeavesNothingBehind() async throws {
        let person = try add(.person, "Sample Person")[0]
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("Brand New")
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })

        records.askToLink()
        #expect(try await eventually { window.focus == "Name or email" })
        try window.type("Brand New")
        try window.press(.down)
        try window.press(.enter)
        try await waitForLabels(in: window)
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try vault.records.rows(RecordQuery()).count == 1)
        #expect(records.sheet == nil)
        window.close()
    }

    @Test func roleAndDatesGoWithTheLink() async throws {
        let person = try add(.person, "Sample Person")[0]
        _ = try add(.org, "Tenants United")
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("tenants")
        try window.press(.enter)
        try await waitForLabels(in: window)
        try window.type("co-chair")
        try window.press(.tab)
        try window.type("nonsense")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type a date like") })
        #expect(try vault.links.links(of: person).isEmpty)
        let field = try #require(window.front.firstResponder as? NSTextView)
        field.selectAll(nil)
        try window.type(TypedDate.text(Timestamp.date(fromDay: "2026-01-02")!, isDay: true))
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.links.first?.details == LinkDetails(role: "co-chair", startedOn: "2026-01-02"))
        window.close()
    }

    // MARK: What the sheet says

    /// The questions, without a window.
    private func ask(_ ids: [String], in section: RecordsModel.Section, find text: String) async throws -> Linking {
        try await select(ids, in: section)
        records.askToLink()
        guard case .link(let linking) = records.sheet else { throw CancellationError() }
        linking.search.text = text
        linking.choose(try #require(linking.search.choice))
        return linking
    }

    @Test func itSaysHowManyAreAlreadyLinked() async throws {
        let people = try add(.person, "One", "Two", "Three")
        let org = try add(.org, "Tenants United")[0]
        try vault.link([people[0]], .memberOf, org)
        let linking = try await ask(people, in: .kind(.person), find: "tenants")
        #expect(linking.labels.map(\.text) == ["member of", "works at", "leads", "related to"])
        #expect(linking.note == "1 of these 3 is already linked this way. It will stay as it is.")
        #expect(linking.canLink)
        linking.label = linking.labels[1]
        #expect(linking.note == nil)
        linking.label = linking.labels[0]
        #expect(records.link(linking))
        #expect(try vault.links.links(of: org).count == 3)

        let again = try await ask(people, in: .kind(.person), find: "tenants")
        #expect(again.note == "They're all linked this way already." && !again.canLink)
        // Someone can have been a member before, too.
        again.draft.ended = TypedDate.text(Timestamp.date(fromDay: "2020-01-01")!, isDay: true)
        #expect(again.note == nil && again.canLink)

        let two = try await ask([people[0], people[1]], in: .kind(.person), find: "tenants")
        #expect(two.note == "They're all linked this way already.")
        let one = try await ask([people[0]], in: .kind(.person), find: "tenants")
        #expect(one.note == "These two are already linked this way." && !one.canLink)
    }

    @Test func mixedRecordsGetWhatFitsThemAll() async throws {
        let ids = try add(.person, "One") + add(.org, "Two")
        _ = try add(.campaign, "Sample Campaign")
        try vault.tags.add(["Sample Tag"], to: ids)
        #expect(try await eventually { !records.tags.isEmpty })
        let linking = try await ask(ids, in: .tag(records.tags[0].id), find: "sample campaign")
        #expect(linking.labels.map(\.text) == ["involved in", "targeted by", "related to"])
    }

    @Test func whenNoTypeFitsItSaysWhatToDo() async throws {
        let person = try add(.person, "One")[0]
        _ = try add(.issue, "Sample Issue")
        for id in try vault.links.types().filter({ $0.fromKinds == nil }).map(\.id) { try vault.hideLinkType(id) }
        let linking = try await ask([person], in: .kind(.person), find: "sample issue")
        #expect(linking.labels.isEmpty && !linking.canLink)
        #expect(linking.note == "No link type fits these records. Add one in Roster → Settings → Link Types.")
    }

    @Test func aRecordIsNotOfferedToItself() async throws {
        let people = try add(.person, "Sample One", "Sample Two")
        try vault.records.archive([try add(.person, "Sample Old")[0]])
        func found(_ ids: [String]) async throws -> [String] {
            try await select(ids, in: .kind(.person))
            records.askToLink()
            guard case .link(let linking) = records.sheet else { return [] }
            linking.search.text = "sample"
            return linking.search.matches.map(\.name)
        }
        // Archived records aren't offered at all.
        #expect(try await found([people[0]]) == ["Sample Two"])
        // One of several can be linked to the others.
        #expect(try await found(people) == ["Sample One", "Sample Two"])
    }

    @Test func choosingAgainKeepsWhatWasTyped() async throws {
        let person = try add(.person, "One")[0]
        _ = try add(.org, "Sample Org")
        let linking = try await ask([person], in: .kind(.person), find: "sample")
        linking.draft.role = "chair"
        linking.chooseAgain()
        #expect(linking.target == nil && linking.search.text == "sample" && linking.draft.role == "chair")
    }

    // MARK: Locking

    /// macOS keeps a closed sheet's window, and whatever its views hold, for as long as it likes.
    @Test(arguments: [1, 2], [true, false]) func closingTheSheetForgetsTheNames(step: Int, isLocking: Bool) async throws {
        let person = try add(.person, "Sample Person")[0]
        _ = try add(.org, "Tenants United")
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("tenants")
        if step == 2 {
            try window.press(.enter)
            try await waitForLabels(in: window)
            try window.type("co-chair")
        }
        guard case .link(let linking) = records.sheet else { return #expect(Bool(false)) }
        if isLocking { records.close() } else { try window.press(.escape) }
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { linking.search.text == "" })
        #expect(linking.search.matches.isEmpty && linking.target == nil && linking.draft == LinkDraft())
        #expect(!linking.title.contains("Sample"))
        linking.search.text = "tenants"
        #expect(linking.search.matches.isEmpty)
        #expect(linking.labels.isEmpty && linking.label == nil)
        if isLocking { #expect(try LinkRepository(vault.reopenedDatabase()).links(of: person).isEmpty) }
        window.close()
    }

    /// The default button can get Return first, and the field would do the same.
    @Test func theFieldsHandleTheirOwnKeys() async throws {
        let person = try add(.person, "Sample Person")[0], org = try add(.org, "Tenants United")[0]
        try await select([person], in: .kind(.person))
        var window = try await sheet()
        try window.press(.escape, isForText: true)
        #expect(try await eventually { window.window.attachedSheet == nil })
        window.close()
        window = try await sheet()
        try window.type("ten")
        try window.press(.enter, isForText: true)
        try await waitForLabels(in: window)
        try window.press(.down, isForText: true)
        try window.press(.enter, isForText: true)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try shown(org) == ["staff: Sample Person"])
        window.close()
    }

    // MARK: Telling records apart

    @Test func theSecondStepSaysWhichOneWasChosen() async throws {
        let org = try add(.org, "Tenants United")[0]
        let people = try add(.person, "Jordan Sample", "Jordan Sample")
        for (number, id) in people.enumerated() { try vault.records.setText("jordan\(number)@example.org", of: .email, for: [id]) }
        try await select([org], in: .kind(.org))
        let window = try await sheet()
        try window.type("jordan1")
        try window.press(.enter)
        try await waitForLabels(in: window)
        #expect(window.shows("jordan1@example.org") && !window.shows("jordan0@example.org"))
        window.close()
    }

    /// A new record's name may still be only typed.
    @Test func theTitleHasTheNameThatWasJustTyped() async throws {
        let person = try add(.person, "New Person")[0]
        try await select([person], in: .kind(.person))
        #expect(try await eventually { records.detail?.id == person })
        records.type("Jordan Sample", in: .name, of: person)
        records.askToLink()
        guard case .link(let linking) = records.sheet else { return #expect(Bool(false)) }
        #expect(linking.title == "Link “Jordan Sample” to…")
    }

    /// Return, Return mustn't say more than Drew meant: most people on a campaign don't lead it.
    @Test(arguments: [(RecordKind.person, RecordKind.campaign, "involved in"), (.campaign, .person, "involves"), (.person, .place, "based in"), (.place, .person, "home to"), (.person, .org, "member of")])
    func theFirstChoiceIsTheModestOne(from: RecordKind, to: RecordKind, label: String) async throws {
        let one = try add(from, "One")[0]
        _ = try add(to, "Two")
        try await select([one], in: .kind(from))
        records.askToLink()
        guard case .link(let linking) = records.sheet else { return #expect(Bool(false)) }
        linking.search.text = "two"
        linking.choose(try #require(linking.search.choice))
        #expect(linking.label?.text == label)
    }

    @Test func commandBracketGoesBackToTheFirstQuestion() async throws {
        let person = try add(.person, "Sample Person")[0]
        _ = try add(.org, "Tenants United")
        try await select([person], in: .kind(.person))
        let window = try await sheet()
        try window.type("ten")
        try window.press(.enter)
        try await waitForLabels(in: window)
        try window.press(.commandBracket)
        #expect(try await eventually { window.focus == "Name or email" })
        window.close()
    }

    // MARK: Edit Links…

    @Test func commandZPutsALinkBackWhileTheListIsOpen() async throws {
        let person = try add(.person, "Sample Person")[0]
        for org in try add(.org, "Org 1", "Org 2", "Org 3") { try vault.link([person], .memberOf, org) }
        try await select([person], in: .kind(.person))
        let window = TestWindow(Host(records: records))
        records.undoManager?.groupsByEvent = false
        records.askToEditLinks()
        #expect(try await eventually { window.views(NSTableView.self).first?.numberOfRows == 3 && window.window.attachedSheet?.firstResponder is NSTableView })
        // Nothing from before the list opened is undone here, because Drew couldn't see it.
        #expect(!window.isEnabled("Undo"))
        try window.press(.delete)
        #expect(try await eventually { records.links.count == 2 && window.isEnabled("Undo") })
        try window.press(.commandZ)
        #expect(try await eventually { records.links.map(\.other.name) == ["Org 1", "Org 2", "Org 3"] })
        #expect(try await eventually { !window.isEnabled("Undo") })
        #expect(records.sheet == .editLinks)
        window.close()
    }

    @Test func linksAreRemovedAndEditedWithTheKeyboard() async throws {
        let person = try add(.person, "Sample Person")[0]
        for org in try add(.org, "Org 1", "Org 2") { try vault.link([person], .memberOf, org) }
        try await select([person], in: .kind(.person))
        let window = TestWindow(Host(records: records))
        records.askToEditLinks()
        #expect(try await eventually { window.window.attachedSheet?.firstResponder is NSTableView })
        #expect(try await eventually { window.views(NSTableView.self).first?.numberOfRows == 2 })
        try window.press(.delete)
        #expect(try await eventually { records.links.map(\.other.name) == ["Org 2"] })
        // The next one is selected, so Return edits it.
        try await Task.sleep(for: .milliseconds(100))
        try window.press(.enter)
        #expect(try await eventually { if case .editLink(let link) = records.sheet { link.other.name == "Org 2" } else { false } })
        window.close()
    }

    @Test func editLinksNeedsALink() async throws {
        let person = try add(.person, "Sample Person")[0]
        #expect(!records.canEditLinks)
        try await select([person], in: .kind(.person))
        records.askToEditLinks()
        #expect(!records.canEditLinks && records.sheet == nil)
        records.selection = []
        records.askToLink()
        #expect(records.sheet == nil)
    }
}
