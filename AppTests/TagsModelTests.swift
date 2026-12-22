import Foundation
import RosterKit
import Testing
@testable import Roster

@MainActor
struct TagsModelTests {
    private let vault: TestVault
    private let model: RecordsModel
    private let undo = UndoManager()
    private let first: Record
    private let second: Record

    init() async throws {
        vault = try TestVault()
        first = try vault.records.create(.person, name: "First")
        second = try vault.records.create(.person, name: "Second")
        model = RecordsModel(database: vault.database)
        undo.groupsByEvent = false
        model.undoManager = undo
        let model = model
        #expect(try await eventually { model.rows.count == 2 })
    }

    private func tags(_ record: Record) throws -> [String]? { try vault.records.record(id: record.id)?.tags.map(\.name) }

    private func use(_ name: String) async throws -> TagUse {
        #expect(try await eventually { model.tags.contains { $0.tag.name == name } })
        return try #require(model.tags.first { $0.tag.name == name })
    }

    // MARK: Typing them

    @Test func typedTagsAreSavedAndUndoneInOneStep() throws {
        model.selection = [first.id]
        #expect(model.text(of: .tags) == "")
        model.type("transit, Housing", in: .tags)
        #expect(try tags(first) == [])
        model.saveDrafts()
        #expect(try tags(first) == ["Housing", "transit"])
        #expect(model.text(of: .tags) == "Housing, transit")
        #expect(undo.undoMenuItemTitle == "Undo Tags Change")
        undo.undo()
        #expect(try tags(first) == [])
        #expect(model.text(of: .tags) == "")
        undo.redo()
        #expect(try tags(first) == ["Housing", "transit"])
        // The same tags in another order aren't a change.
        model.type("Transit,  housing,", in: .tags)
        model.saveDrafts()
        undo.undo()
        #expect(!undo.canUndo)
    }

    @Test func lockingSavesHalfTypedTags() throws {
        model.selection = [first.id]
        model.type("Housing, tra", in: .tags)
        model.close()
        #expect(try vault.reopened().record(id: first.id)?.tags.map(\.name) == ["Housing", "tra"])
    }

    @Test func addingTagsToSeveralRecordsIsOneStep() throws {
        model.selection = [first.id]
        model.type("Housing", in: .tags)
        model.saveDrafts()
        model.addTags("housing, Youth", to: [first.id, second.id])
        #expect(try tags(first) == ["Housing", "Youth"])
        #expect(try tags(second) == ["Housing", "Youth"])
        undo.undo()
        #expect(try tags(first) == ["Housing"])
        #expect(try tags(second) == [])
        model.addTags(" , ", to: [first.id])
        #expect(model.problem == nil)
    }

    // MARK: Renaming and deleting

    @Test func renamingSaysWhenTheNameIsTaken() async throws {
        model.addTags("Housing, Transit", to: [first.id])
        let housing = try await use("Housing")
        #expect(model.renameTag(housing.id, to: "transit") == "Another tag already has that name. Choose a different one.")
        #expect(model.renameTag(housing.id, to: "Homes") == nil)
        #expect(try tags(first) == ["Homes", "Transit"])
        #expect(undo.undoMenuItemTitle == "Undo Rename Tag")
        undo.undo()
        #expect(try tags(first) == ["Housing", "Transit"])
        #expect(model.problem == nil)
    }

    @Test func deletingTheTagThatIsShowingLeavesItsList() async throws {
        model.addTags("Housing", to: [first.id, second.id])
        let housing = try await use("Housing")
        model.section = .tag(housing.id)
        #expect(try await eventually { model.rowsSection == .tag(housing.id) && model.rows.count == 2 })
        model.deleteTag(housing.id)
        #expect(model.section == .kind(.person))
        #expect(try tags(first) == [])
        #expect(undo.undoMenuItemTitle == "Undo Delete Tag")
        undo.undo()
        #expect(try tags(second) == ["Housing"])
        #expect(try await use("Housing") == housing)
    }

    /// Undoing the only use of a new tag deletes it, which can happen while its list is showing.
    @Test func aListWhoseTagIsGoneCloses() async throws {
        model.addTags("Housing", to: [first.id])
        model.section = .tag(try await use("Housing").id)
        undo.undo()
        #expect(try await eventually { model.section == .kind(.person) })
    }

    @Test func lockingClosesWhateverIsOpen() async throws {
        model.addTags("Housing", to: [first.id])
        model.sheet = .deleteTag(try await use("Housing").tag)
        model.close()
        #expect(model.sheet == nil)
        #expect(model.tags == [])
    }
}
