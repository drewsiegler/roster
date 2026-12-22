import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Roster → Settings → Link Types.
@MainActor
struct LinkTypeSettingsTests {
    private let test: TestApp
    private var records: RecordsModel { test.model.records! }
    private var types: LinkTypesModel { records.linkTypes }

    init() throws { test = try TestApp() }

    private func tab() async throws -> TestWindow {
        let window = TestWindow(LinkTypeSettingsView().frame(width: 500).environment(test.model))
        #expect(try await eventually { types.types.count == 16 })
        #expect(try await eventually { window.views(NSTableView.self).first?.numberOfRows == 16 })
        return window
    }

    private func mentors() throws -> LinkType {
        try records.linkRepository.addType(name: "mentors", inverseName: "mentored by", isSymmetric: false, fromKinds: [.person], toKinds: [.person])
    }

    private func linkedPeople(_ type: LinkType) throws -> [String] {
        let ids = try (1...2).map { try records.records.create(.person, name: "Sample Person \($0)").id }
        try records.linkRepository.link([ids[0]], to: .record(ids[1]), as: type.label(isForward: true), LinkDetails())
        return ids
    }

    // MARK: Adding

    @Test func addingWithTheKeyboard() async throws {
        let window = try await tab()
        types.sheet = .add
        #expect(try await eventually { window.focus == "Like mentors" })
        try window.type("mentors")
        #expect(try await eventually { window.shows("Person · mentors · Person") })
        try window.press(.tab)
        #expect(try await eventually { window.focus == "Like mentored by" })
        try window.type("mentored by")
        #expect(try await eventually { window.shows("Person · mentored by · Person") })
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil && types.types.count == 17 })
        let added = try #require(types.types.last?.type)
        #expect(added.name == "mentors" && added.inverseName == "mentored by" && added.fromKinds == [.person] && added.toKinds == [.person])
        #expect(types.selection == added.id)
        window.close()
    }

    @Test func aTypeThatReadsTheSameBothWays() async throws {
        let window = try await tab()
        var draft = LinkTypeDraft()
        draft.name = "neighbor of"
        draft.isSymmetric = true
        #expect(draft.examples == ["Person · neighbor of · Person"])
        #expect(types.save(draft) == nil)
        #expect(try await eventually { types.types.last?.type.isSymmetric == true })
        window.close()
    }

    @Test func whatIsWrongStaysInTheSheet() async throws {
        let window = try await tab()
        types.sheet = .add
        #expect(try await eventually { window.focus == "Like mentors" })
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type how it reads.") })
        try window.type("knows")
        #expect(try await eventually { !window.shows("Type how it reads.") })
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type how it reads from the other side.") })
        try window.press(.tab)
        #expect(try await eventually { window.focus == "Like mentored by" })
        try window.type("x")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { window.shows("Another link type already reads like that.") })
        #expect(types.types.count == 16 && types.sheet == .add)
        window.close()
    }

    /// The checkboxes have to work without the mouse.
    @Test func theCheckboxesAreReachedWithTab() async throws {
        let window = try await tab()
        types.sheet = .add
        #expect(try await eventually { window.focus == "Like mentors" })
        try window.type("neighbor of")
        try window.press(.tab)
        #expect(try await eventually { window.focus == "Like mentored by" })
        func tabAndSpace() async throws {
            try window.press(.tab)
            try await Task.sleep(for: .milliseconds(100))
            try window.press(.space)
            try await Task.sleep(for: .milliseconds(100))
        }
        try await tabAndSpace()
        #expect(try await eventually { !window.shows("From the other side") })
        // People, then orgs.
        try window.press(.tab)
        try await Task.sleep(for: .milliseconds(100))
        try await tabAndSpace()
        try window.press(.enter)
        #expect(try await eventually { types.types.count == 17 })
        #expect(types.types.last?.type.isSymmetric == true && types.types.last?.type.fromKinds == [.person, .org])
        window.close()
    }

    @Test func theSameWordsOnBothSidesNeedTheCheckbox() throws {
        var draft = LinkTypeDraft()
        draft.name = "neighbor of"
        draft.inverseName = "Neighbor of"
        #expect(types.save(draft) == "Use different words for each side, or check “It reads the same from both sides”.")
        draft.isSymmetric = true
        #expect(types.save(draft) == nil)
        var rename = LinkTypeDraft(try mentors())
        rename.inverseName = rename.name
        #expect(types.save(rename, renaming: try #require(try records.linkRepository.types().last)) == "Use different words for each side.")
    }

    @Test func eachSideNeedsAKind() throws {
        var draft = LinkTypeDraft()
        draft.name = "funds"
        draft.inverseName = "funded by"
        draft.toKinds = []
        #expect(types.save(draft) == "Choose at least one kind for each side.")
        draft.toKinds = Set(RecordKind.allCases)
        #expect(draft.examples == ["Person · funds · Person", "Person · funded by · Person"])
        #expect(types.save(draft) == nil)
        #expect(try records.linkRepository.types().last?.toKinds == nil)
    }

    // MARK: Renaming, hiding and deleting

    @Test func aNewNameShowsInAnOpenRecordRightAway() async throws {
        let type = try #require(try records.linkRepository.types().first { $0.id == BuiltInLinkType.knows.id })
        let person = try linkedPeople(type)[0]
        #expect(try await eventually { records.rows.count == 2 })
        records.selection = [person]
        let detail = TestWindow(DetailView(records: records).frame(width: 340, height: 900))
        #expect(try await eventually { detail.shows("knows") })
        let window = try await tab()
        types.selection = type.id
        types.sheet = .rename(type)
        #expect(try await eventually { window.focus == "Like mentors" })
        #expect(!window.shows("From the other side"))
        try window.type("knows well")
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { detail.shows("knows well") })
        window.close()
        detail.close()
    }

    @Test func returnRenamesAndDeleteDeletes() async throws {
        let type = try mentors()
        let window = TestWindow(LinkTypeSettingsView().frame(width: 500).environment(test.model))
        #expect(try await eventually { window.views(NSTableView.self).first?.numberOfRows == 17 })
        let table = try #require(window.views(NSTableView.self).first)
        window.window.makeFirstResponder(table)
        table.selectRowIndexes([16], byExtendingSelection: false)
        #expect(try await eventually { types.selection == type.id && window.isEnabled("Delete") })
        try window.press(.enter)
        #expect(try await eventually { window.focus == "Like mentors" })
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        window.window.makeFirstResponder(table)
        try window.press(.delete)
        #expect(try await eventually { types.types.count == 16 })
        #expect(types.selection == types.types.last?.id)
        window.close()
    }

    @Test func spaceHidesAndCommandNAdds() async throws {
        let window = try await tab()
        let table = try #require(window.views(NSTableView.self).first)
        window.window.makeFirstResponder(table)
        table.selectRowIndexes([0], byExtendingSelection: false)
        #expect(try await eventually { types.selection == BuiltInLinkType.memberOf.id })
        try window.press(.space)
        #expect(try await eventually { types.types.first?.type.isHidden == true })
        try window.press(.space)
        #expect(try await eventually { types.types.first?.type.isHidden == false })
        try window.press(.commandN)
        #expect(try await eventually { types.sheet == .add })
        window.close()
    }

    @Test func deletingSaysWhyItCannot() async throws {
        let type = try mentors()
        _ = try linkedPeople(type)
        let window = TestWindow(LinkTypeSettingsView().frame(width: 500).environment(test.model))
        #expect(try await eventually { types.types.last?.count == 1 })
        types.selection = type.id
        #expect(try await eventually { window.shows("Hide it instead, or remove its links first.") })
        #expect(!window.isEnabled("Delete") && window.isEnabled("Rename…"))
        types.selection = BuiltInLinkType.memberOf.id
        #expect(try await eventually { window.shows("so it can’t be deleted") })
        #expect(!window.isEnabled("Delete"))
        // The Delete key does nothing either.
        types.deleteSelected()
        #expect(try records.linkRepository.types().count == 17)
        window.close()
    }

    @Test func hiding() async throws {
        let window = try await tab()
        types.setHidden(true, BuiltInLinkType.introduced.id)
        #expect(try await eventually { types.types.first { $0.id == BuiltInLinkType.introduced.id }?.type.isHidden == true })
        types.setHidden(false, BuiltInLinkType.introduced.id)
        #expect(try await eventually { types.types.allSatisfy { !$0.type.isHidden } })
        window.close()
    }

    @Test func theListSaysWhatEachTypeLinks() throws {
        let types = try records.linkRepository.types()
        func kinds(_ type: BuiltInLinkType) -> String { types.first { $0.id == type.id }!.kindsText }
        #expect(kinds(.memberOf) == "Person → Org")
        #expect(kinds(.knows) == "Person ↔ Person")
        #expect(kinds(.hosted) == "Person, Org → Event")
        #expect(kinds(.relatedTo) == "Any ↔ Any")
        #expect(types.map(\.readsText).prefix(1) == ["member of / members"])
        #expect(types.first { $0.id == BuiltInLinkType.knows.id }?.readsText == "knows")
    }

    /// Otherwise ⌘N in the sheet would add a person in the window behind it.
    @Test func menusAreOffWhileItsSheetIsOpen() {
        #expect(test.model.canActFromMenus)
        types.sheet = .add
        #expect(!test.model.canActFromMenus)
        types.sheet = nil
        #expect(test.model.canActFromMenus)
    }

    // MARK: Locking

    @Test func lockingEmptiesTheTabAndClosesItsSheet() async throws {
        let window = try await tab()
        let types = types
        types.sheet = .add
        #expect(try await eventually { window.focus == "Like mentors" })
        try window.type("something private")
        test.model.lock(.menu)
        #expect(types.types.isEmpty && types.sheet == nil && types.selection == nil)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(try await eventually { window.views(NSTableView.self).isEmpty })
        var draft = LinkTypeDraft()
        draft.name = "mentors"
        draft.inverseName = "mentored by"
        #expect(types.save(draft) != nil)
        try await test.model.unlock()
        #expect(try records.linkRepository.types().count == 16)
        window.close()
    }

    @Test func itsSheetsAreHiddenFromScreenSharing() async throws {
        test.model.setHidesFromScreenSharing(true)
        let window = try await tab()
        for sheet in [LinkTypesModel.Sheet.add, .rename(try records.linkRepository.types()[0])] {
            types.sheet = sheet
            #expect(try await eventually { window.window.attachedSheet?.sharingType == NSWindow.SharingType.none })
            types.sheet = nil
            #expect(try await eventually { window.window.attachedSheet == nil })
        }
        window.close()
    }
}
