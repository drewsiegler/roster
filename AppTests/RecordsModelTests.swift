import Foundation
import RosterKit
import Testing
@testable import Roster

@MainActor
struct RecordsModelTests {
    private let vault: TestVault

    init() throws {
        vault = try TestVault()
    }

    private func openModel(selecting record: Record? = nil) async throws -> RecordsModel {
        let model = RecordsModel(database: vault.database)
        if let record {
            #expect(try await eventually { model.rows.contains { $0.id == record.id } })
            model.selection = [record.id]
            #expect(model.detail?.id == record.id)
        }
        return model
    }

    // MARK: Saving

    @Test func lockingSavesWhatWasBeingTyped() async throws {
        let record = try vault.records.create(.person, name: "Before")
        let model = try await openModel(selecting: record)
        model.draftNotes("Half a sent")
        model.type("After", in: .name)
        model.type("555-0100", in: .phone)
        #expect(try vault.records.record(id: record.id)?.notes == "")
        model.close()
        let saved = try #require(try vault.reopened().record(id: record.id))
        #expect(saved.notes == "Half a sent")
        #expect(saved.name == "After")
        #expect(saved.phone == "555-0100")
    }

    @Test func notesSaveThemselvesAfterAPause() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let model = try await openModel(selecting: record)
        model.draftNotes("One")
        model.draftNotes("One two")
        #expect(model.notes == "One two")
        #expect(try await eventually { try vault.records.record(id: record.id)?.notes == "One two" })
        #expect(model.notes == "One two")
    }

    @Test func movingToAnotherRecordSavesTheFirst() async throws {
        let first = try vault.records.create(.person, name: "First")
        let second = try vault.records.create(.person, name: "Second")
        let model = try await openModel(selecting: first)
        model.type("a@example.org", in: .email)
        model.selection = [second.id]
        #expect(model.text(of: .email) == "")
        #expect(try vault.records.record(id: first.id)?.email == "a@example.org")
        #expect(try vault.records.record(id: second.id)?.email == nil)
    }

    /// A view can outlast its record for a moment.
    @Test func typingMeantForAnotherRecordIsIgnored() async throws {
        let first = try vault.records.create(.person, name: "First")
        let second = try vault.records.create(.person, name: "Second")
        let model = try await openModel(selecting: second)
        model.type("555-0100", in: .phone, of: first.id)
        model.draftNotes("Late", of: first.id)
        model.saveDrafts()
        for record in [first, second] {
            #expect(try vault.records.record(id: record.id)?.phone == nil)
            #expect(try vault.records.record(id: record.id)?.notes == "")
        }
        #expect(model.text(of: .name, in: first) == "First")
    }

    @Test func aBlankNameIsNotSaved() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let model = try await openModel(selecting: record)
        model.type("  ", in: .name)
        #expect(model.text(of: .name) == "  ")
        model.saveDrafts()
        #expect(model.text(of: .name) == "Sample")
        #expect(try vault.records.record(id: record.id)?.name == "Sample")
    }

    // MARK: Moving around

    @Test func rowsCountsAndDetailFollowChanges() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let model = try await openModel(selecting: record)
        try vault.records.setText("Changed", of: .name, for: [record.id])
        _ = try vault.records.create(.org, name: "Org")
        #expect(try await eventually { model.rows.first?.name == "Changed" && model.detail?.name == "Changed" && model.counts == [.person: 1, .org: 1] })
    }

    @Test func switchingSectionsKeepsEachKindsSort() async throws {
        let model = try await openModel()
        model.sort = RecordSort(field: .email, ascending: false)
        model.section = .kind(.org)
        #expect(model.query == RecordQuery(kind: .org, needsLastContact: true))
        model.sort = RecordSort(field: .category)
        model.section = .kind(.person)
        #expect(model.sort == RecordSort(field: .email, ascending: false))
        model.section = .archive
        #expect(model.query == RecordQuery(scope: .archivedOnly))
        model.section = .tag("t1")
        #expect(model.query == RecordQuery(tagID: "t1"))
    }

    @Test func newRecordsAreSelectedEvenWhenASearchWouldHideThem() async throws {
        _ = try vault.records.create(.person, name: "Sample")
        let model = try await openModel()
        model.query.searchText = "sample"
        model.newRecord()
        #expect(model.detail?.name == "New Person")
        #expect(try await eventually { model.rows.count == 2 })
        #expect(model.selection.count == 1)

        model.section = .archive
        model.newRecord(.place)
        #expect(model.section == .kind(.place))
        #expect(try await eventually { model.rows.map(\.name) == ["New Place"] })
        #expect(model.selection == [model.rows[0].id])
    }

    /// Otherwise the detail column would close while Drew is typing in it.
    @Test func editingAwayASearchWordKeepsTheRecordOpen() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        try vault.records.setNotes("tangerines", for: record.id)
        let model = try await openModel()
        model.query.searchText = "tangerines"
        #expect(try await eventually { model.rows.count == 1 })
        model.selection = [record.id]
        model.draftNotes("plums")
        model.saveDrafts()
        #expect(try await eventually { model.rows.isEmpty })
        #expect(model.detail?.notes == "plums")

        // A new search is different: a record that isn't showing isn't selected.
        model.query.searchText = "nothing"
        #expect(try await eventually { model.selection.isEmpty && model.detail == nil })
    }

    // MARK: Undo

    private func openModelWithUndo(selecting record: Record? = nil) async throws -> (RecordsModel, UndoManager) {
        let model = try await openModel(selecting: record)
        let undoManager = UndoManager()
        // In the app, everything between two mouse or key events undoes together. Tests have no events.
        undoManager.groupsByEvent = false
        model.undoManager = undoManager
        return (model, undoManager)
    }

    @Test func undoAndRedoATypedField() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let (model, undo) = try await openModelWithUndo(selecting: record)
        model.type("555-0100", in: .phone)
        model.saveDrafts()
        model.type("555-0199", in: .phone)
        model.saveDrafts()
        #expect(undo.undoMenuItemTitle == "Undo Phone Change")
        undo.undo()
        #expect(model.text(of: .phone) == "555-0100")
        undo.undo()
        #expect(model.text(of: .phone) == "")
        #expect(!undo.canUndo)
        undo.redo()
        undo.redo()
        #expect(model.text(of: .phone) == "555-0199")
        #expect(try vault.records.record(id: record.id)?.phone == "555-0199")
    }

    @Test func undoAndRedoAChangeToSeveralRecords() async throws {
        let ids = try ["A", "B", "C"].map { try vault.records.create(.person, name: $0).id }
        try vault.records.setEngagement(1, for: [ids[0]])
        let (model, undo) = try await openModelWithUndo()
        func ranks() throws -> [Int?] { try ids.map { try vault.records.record(id: $0)?.engagementRank } }
        model.setEngagement(4, for: ids)
        #expect(try ranks() == [4, 4, 4])
        undo.undo()
        #expect(try ranks() == [1, nil, nil])
        undo.redo()
        #expect(try ranks() == [4, 4, 4])
        #expect(undo.undoMenuItemTitle == "Undo Engagement Change")
    }

    @Test func undoAndRedoArchiving() async throws {
        let ids = try ["A", "B"].map { try vault.records.create(.org, name: $0).id }
        let (model, undo) = try await openModelWithUndo()
        model.section = .kind(.org)
        #expect(try await eventually { model.rowsSection == .kind(.org) && model.rows.count == 2 })
        model.selection = Set(ids)
        model.archiveTargets()
        #expect(try await eventually { model.rowsSection == .kind(.org) && model.rows.isEmpty })
        undo.undo()
        #expect(try await eventually { model.rows.count == 2 })
        undo.redo()
        #expect(try await eventually { model.rows.isEmpty })
        model.section = .archive
        #expect(try await eventually { model.rowsSection == .archive && model.rows.count == 2 })
        model.selection = [ids[0]]
        model.restoreTargets()
        #expect(try await eventually { model.rows.count == 1 })
        #expect(undo.undoMenuItemTitle == "Undo Restore")
        undo.undo()
        #expect(try await eventually { model.rows.count == 2 })
    }

    /// Otherwise ⌘Z could change a row that's scrolled out of sight.
    @Test func undoingSelectsWhatItChanged() async throws {
        let first = try vault.records.create(.person, name: "First")
        let second = try vault.records.create(.person, name: "Second")
        let (model, undo) = try await openModelWithUndo(selecting: first)
        model.edit(.email, to: "a@example.org", for: [first.id])
        model.selection = [second.id]
        undo.undo()
        #expect(model.selection == [first.id])
        #expect(model.detail?.email == nil)

        // Another list doesn't show people, so its selection stays.
        model.section = .kind(.org)
        #expect(try await eventually { model.rowsSection == .kind(.org) })
        undo.redo()
        #expect(model.selection.isEmpty)
        #expect(try vault.records.record(id: first.id)?.email == "a@example.org")
    }

    /// The notes undo their own typing while they're open. Afterward, all of it undoes at once.
    @Test func notesCanBeUndoneAfterLeavingTheRecord() async throws {
        let first = try vault.records.create(.person, name: "First")
        let second = try vault.records.create(.person, name: "Second")
        try vault.records.setNotes("Long story", for: first.id)
        let (model, undo) = try await openModelWithUndo(selecting: first)
        model.draftNotes("Oops")
        model.saveDrafts()
        model.draftNotes("Oops, gone")
        #expect(!undo.canUndo)
        model.selection = [second.id]
        #expect(try vault.records.record(id: first.id)?.notes == "Oops, gone")
        #expect(undo.undoMenuItemTitle == "Undo Notes Change")
        undo.undo()
        #expect(model.notes == "Long story")
        #expect(model.detail?.id == first.id)
        undo.redo()
        #expect(model.notes == "Oops, gone")
    }

    /// Drew can type a phone number and go straight to a menu.
    @Test func whatWasTypedFirstIsUndoneLast() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let (model, undo) = try await openModelWithUndo(selecting: record)
        model.type("555-0100", in: .phone)
        model.setEngagement(2, for: [record.id])
        #expect(model.detail?.phone == "555-0100")
        undo.undo()
        #expect(model.detail?.engagementRank == nil)
        #expect(model.detail?.phone == "555-0100")
        undo.undo()
        #expect(model.detail?.phone == nil)
        #expect(!undo.canUndo)
    }

    @Test func changingNothingAddsNothingToUndo() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let (model, undo) = try await openModelWithUndo(selecting: record)
        model.edit(.phone, to: " ", for: [record.id])
        model.type("", in: .name)
        model.saveDrafts()
        model.selection = []
        #expect(!undo.canUndo)
    }

    /// It holds names and numbers, and the recovery key screen shares the window's.
    @Test func theUndoHistoryIsEmptyBeforeUnlockingAndAfterLocking() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let model = try await openModel(selecting: record)
        let undo = UndoManager()
        undo.registerUndo(withTarget: vault) { _ in }
        model.undoManager = undo
        #expect(!undo.canUndo)
        model.edit(.phone, to: "555-0100", for: [record.id])
        #expect(undo.canUndo)
        undo.undo()
        #expect(undo.canRedo)
        model.type("555-0199", in: .phone)
        model.close()
        #expect(!undo.canUndo && !undo.canRedo)
    }

    // MARK: New records

    @Test func aNewRecordCanBeTakenBackUntilSomethingIsInIt() async throws {
        let model = try await openModel()
        model.newRecord(.org)
        let id = model.recordToName ?? ""
        #expect(model.selection == [id])
        model.type("Half a na", in: .name)
        model.discardDraft(of: .name)
        model.removeNewRecord()
        #expect(model.selection.isEmpty)
        #expect(try vault.records.record(id: id) == nil)

        model.newRecord(.org)
        let kept = model.recordToName ?? ""
        model.edit(.email, to: "a@example.org", for: [kept])
        model.removeNewRecord()
        #expect(model.selection == [kept])
        #expect(try vault.records.record(id: kept) != nil)
    }

    // MARK: Locking

    @Test func closingDropsEverything() async throws {
        let record = try vault.records.create(.person, name: "Sample")
        let model = try await openModel(selecting: record)
        #expect(try await eventually { !model.counts.isEmpty })
        model.close()
        #expect(model.rows.isEmpty)
        #expect(model.counts.isEmpty)
        #expect(model.selection.isEmpty)
        #expect(model.detail == nil)
        // Views can still call these while they disappear.
        model.type("Late", in: .name)
        model.draftNotes("Late")
        model.newRecord()
        model.saveDrafts()
        #expect(model.notes == "")
        #expect(try vault.reopened().rows(RecordQuery()).map(\.name) == ["Sample"])
    }

    @Test func theModelIsFreedAfterClosing() async throws {
        weak var freed: RecordsModel?
        do {
            let model = try await openModel(selecting: try vault.records.create(.person, name: "Sample"))
            model.draftNotes("x")
            freed = model
            model.close()
        }
        #expect(try await eventually { freed == nil })
    }

    /// The whole path, through the same call the idle timer makes.
    @Test func everyWayOfLockingSavesFirst() async throws {
        let url = vault.folder.appending(path: "Vault/roster.sqlite")
        let session = VaultSession(databaseURL: url, keyStore: FakeKeyStore())
        let app = AppModel(settings: AppSettings(defaults: try #require(UserDefaults(suiteName: UUID().uuidString))), vault: session)
        try session.beginOnboarding()
        let recoveryKey = try #require(session.pendingRecoveryKey)
        try app.finishOnboarding(confirmation: recoveryKey.groups.suffix(2).joined())
        let records = try #require(app.records)
        records.newRecord(.org)
        records.draftNotes("Still typing")
        app.lock(.idle)
        #expect(app.records == nil)
        #expect(!app.isUnlocked)

        try app.recover(with: recoveryKey.formatted)
        let reopened = try #require(app.records)
        reopened.section = .kind(.org)
        #expect(try await eventually { reopened.rows.count == 1 })
        reopened.selection = [reopened.rows[0].id]
        #expect(reopened.notes == "Still typing")
        app.lock(.menu)
    }
}
