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
        #expect(model.query == RecordQuery(kind: .org))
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
