import AppKit
import OSLog
import RosterKit
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Roster

/// File → Export List as CSV… and Export Everything as JSON…, which write files that aren't encrypted.
@MainActor
struct ExportSheetTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let asked = Asked()
    /// A folder of its own, so nothing else can show up beside the file.
    private let folder: URL

    /// What Touch ID and the save panel were asked, and what they answer.
    @MainActor private final class Asked {
        var reasons: [String] = []
        var names: [String] = []
        var types: [UTType] = []
        var allows = true
        var destination: URL?
        /// Runs while Touch ID asks, or while the panel is open.
        var whileAsking: () -> Void = {}
        var whileChoosing: () -> Void = {}
    }

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
        folder = vault.folder.appending(path: "Exports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let asked = asked
        asked.destination = folder.appending(path: "export.csv")
        records.confirmPresence = { reason in
            asked.reasons.append(reason)
            asked.whileAsking()
            return asked.allows
        }
        records.chooseExportFile = { name, type in
            asked.names.append(name)
            asked.types.append(type)
            asked.whileChoosing()
            return asked.destination
        }
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private var exporting: ExportModel? { if case .exporting(let model) = records.sheet { model } else { nil } }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    private func export(_ model: ExportModel) async {
        records.runExport(model)
        await model.work?.value
    }

    private var written: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    private func showsPeople(_ count: Int) async throws -> Bool {
        records.section = .kind(.person)
        return try await eventually { records.rowsQuery == records.query && records.rows.count == count }
    }

    /// Ada, Ben and Dee match "Placeholder"; Cleo doesn't, and Eve is archived.
    private func makePeople() throws -> (languages: CustomField, volunteer: CustomField, rent: String) {
        let ada = try vault.records.create(.person, name: "Ada Placeholder").id
        let ben = try vault.records.create(.person, name: "Ben Placeholder").id
        let dee = try vault.records.create(.person, name: "=Dee Placeholder").id
        _ = try vault.records.create(.person, name: "Cleo Example")
        let eve = try vault.records.create(.person, name: "Eve Placeholder").id
        _ = try vault.records.archive([eve])
        try vault.records.setText("ada@example.org", of: .email, for: [ada])
        try vault.records.setText("+1 555-010-0101", of: .phone, for: [ben])
        try vault.records.setText("-12", of: .pronouns, for: [dee])
        try vault.tags.add(["housing", "food"], to: [ada])
        _ = try vault.records.setEngagement(2, for: [ada])
        let languages = try vault.addColumn("Languages", .multiChoice, choices: ["Spanish", "English"])
        let volunteer = try vault.addColumn("Volunteer", .checkbox)
        try vault.fields.set(languages.value(choosing: languages.choices.map(\.id).reversed()), of: languages.id, for: [ada])
        try vault.fields.set("1", of: volunteer.id, for: [ben])
        let rent = try vault.records.create(.issue, name: "Rent").id
        try vault.stances.set(.ally, on: rent, for: [ada])
        return (languages, volunteer, rent)
    }

    // MARK: The list

    @Test func theCSVIsTheListAsItShowsWithItsColumnsFiltersAndOrder() async throws {
        let (languages, volunteer, rent) = try makePeople()
        #expect(try await showsPeople(4))
        records.fieldsChanged()
        #expect(try await eventually { records.fields.count == 2 && records.issues.count == 1 })
        for column in records.layout.columns where column.isVisible { records.setColumn(column.id, isVisible: false) }
        for column: ColumnID in [.field(.phone), .field(.email), .field(.tags), .field(.pronouns), .field(.engagement), .field(.createdAt), .custom(languages.id), .custom(volunteer.id), .stance(rent)] {
            records.setColumn(column, isVisible: true)
        }
        // Moved, so the order can only be the list's.
        var columns = records.layout.columns
        columns.move(fromOffsets: IndexSet(integer: try #require(columns.firstIndex { $0.id == .stance(rent) })), toOffset: 1)
        records.arrange(columns)
        records.searchText = "placeholder"
        records.sort = RecordSort(column: .field(.name), ascending: false)
        #expect(try await eventually { records.rowsQuery == records.query && records.rows.count == 3 })

        records.askToExportList()
        let model = try #require(exporting)
        await export(model)
        #expect(model.step == .done && model.exported == 3)
        let rows = try DelimitedText.rows(in: Data(contentsOf: try #require(asked.destination)))
        let titles: [ColumnID: String] = [
            .field(.name): "Name", .field(.phone): RecordField.phone.title, .field(.email): RecordField.email.title,
            .field(.tags): RecordField.tags.title, .field(.pronouns): RecordField.pronouns.title, .field(.createdAt): RecordField.createdAt.title,
            .field(.engagement): RecordField.engagement.title,
            .custom(languages.id): "Languages", .custom(volunteer.id): "Volunteer", .stance(rent): "Stance: Rent",
        ]
        let shown = records.layout.columns.filter(\.isVisible).map(\.id)
        #expect(shown[1] == .stance(rent) && shown.count == 10)
        #expect(rows.first == shown.map { titles[$0] ?? "?" })
        #expect(rows.count == 4)
        let names = rows.dropFirst().map { $0[0] }
        #expect(names == records.rows.map { $0.name.hasPrefix("=") ? "'" + $0.name : $0.name })
        func cell(_ name: String, _ column: ColumnID) throws -> String {
            let row = try #require(rows.first { $0[0] == name })
            return row[try #require(shown.firstIndex(of: column))]
        }
        #expect(try cell("Ada Placeholder", .field(.email)) == "ada@example.org")
        #expect(try cell("Ada Placeholder", .field(.tags)) == "food, housing")
        let adasLanguages = try cell("Ada Placeholder", .custom(languages.id))
        #expect(adasLanguages == "Spanish; English")
        #expect(try cell("Ada Placeholder", .stance(rent)) == "Ally")
        #expect(try cell("Ada Placeholder", .custom(volunteer.id)) == "")
        #expect(try cell("Ben Placeholder", .custom(volunteer.id)) == "Yes")
        #expect(try cell("Ben Placeholder", .field(.phone)) == "+1 555-010-0101")
        #expect(try cell("'=Dee Placeholder", .field(.pronouns)) == "-12")
        #expect(try cell("Ada Placeholder", .field(.engagement)) == records.levels[.person]?.first { $0.rank == 2 }?.name)
        // In the Mac's time zone, as the list shows it.
        let ben = try #require(records.rows.first { $0.name == "Ben Placeholder" })
        let created = try #require(ben[.createdAt].flatMap(Timestamp.date(from:)))
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.dateFormat = "yyyy-MM-dd HH:mm"
        #expect(try cell("Ben Placeholder", .field(.createdAt)) == local.string(from: created))
        #expect(asked.names == ["Roster List \(records.today).csv"] && asked.types == [.commaSeparatedText])
    }

    @Test func aColumnDeletedWhileTheSheetIsOpenIsLeftOut() async throws {
        let (languages, _, _) = try makePeople()
        #expect(try await showsPeople(4))
        records.fieldsChanged()
        #expect(try await eventually { records.fields.count == 2 })
        records.setColumn(.custom(languages.id), isVisible: true)
        records.askToExportList()
        let model = try #require(exporting)
        try vault.fields.delete(languages.id)
        records.fieldsChanged()
        await export(model)
        let rows = try DelimitedText.rows(in: Data(contentsOf: try #require(asked.destination)))
        #expect(!rows[0].contains("Languages"))
        #expect(rows.allSatisfy { $0.count == rows[0].count })
    }

    @Test func anExportedListImportsBackTheSame() async throws {
        _ = try makePeople()
        #expect(try await showsPeople(4))
        records.askToExportList()
        await export(try #require(exporting))
        let rows = try DelimitedText.rows(in: Data(contentsOf: try #require(asked.destination)))
        let columns = ImportColumns(kind: .person, headings: rows[0], targets: rows[0].indices.map { $0 == 0 ? .field(.name) : .ignore })
        #expect(Set(columns.records(from: Array(rows.dropFirst())).map(\.name)) == Set(records.rows.map(\.name)))
    }

    @Test func thereIsNoListToExportInTheSpectrumOrWhenItsEmpty() async throws {
        #expect(try await showsPeople(0))
        #expect(!records.canExportList)
        records.askToExportList()
        #expect(records.sheet == nil)
        _ = try makePeople()
        #expect(try await eventually { records.rows.count == 4 })
        #expect(records.canExportList)
        records.section = .spectrum(try #require(try vault.records.rows(RecordQuery(kind: .issue)).first).id)
        #expect(!records.canExportList)
    }

    // MARK: Everything

    @Test func everythingIsJSONWithTheArchiveToo() async throws {
        _ = try makePeople()
        asked.destination = folder.appending(path: "everything.json")
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(model.step == .done)
        let destination = try #require(asked.destination)
        let file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: destination)) as? [String: Any])
        let tables = try #require(file["tables"] as? [String: [[String: Any]]])
        #expect(tables["record"]?.count == 6)
        #expect(tables["record"]?.contains { $0["name"] as? String == "Eve Placeholder" } == true)
        #expect(asked.names == ["Roster \(records.today).json"] && asked.types == [.json])
    }

    /// macOS soon forgets "info" lines, and the log is how Drew's own tests are checked.
    @Test func theLogKeepsThatAnExportHappenedAndNothingElse() async throws {
        _ = try makePeople()
        #expect(try await showsPeople(4))
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let start = store.position(date: .now)
        records.askToExportList()
        await export(try #require(exporting))
        let lines = try store.getEntries(at: start, matching: NSPredicate(format: "category == 'export'")).compactMap { $0 as? OSLogEntryLog }
        #expect(lines.contains { $0.composedMessage == "Exported a list." && $0.level == .notice })
        #expect(lines.allSatisfy { ["Exported a list.", "Exported everything.", "Exported contact cards."].contains($0.composedMessage) })
    }

    // MARK: When nothing is written

    @Test func nothingIsWrittenWithoutTouchID() async throws {
        _ = try makePeople()
        asked.allows = false
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(asked.reasons.count == 1 && asked.names.isEmpty)
        #expect(written.isEmpty)
        // Drew can try again.
        #expect(model.step == .asking && records.sheet == .exporting(model))
    }

    @Test func nothingIsWrittenAfterCancel() async throws {
        _ = try makePeople()
        asked.destination = nil
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(asked.names.count == 1 && written.isEmpty)
        #expect(model.step == .asking && records.sheet == .exporting(model))
    }

    @Test func lockingWhileTouchIDAsksWritesNothing() async throws {
        _ = try makePeople()
        asked.whileAsking = { records.close() }
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(records.sheet == nil && asked.names.isEmpty && written.isEmpty)
    }

    @Test func lockingWhileThePanelIsOpenWritesNothing() async throws {
        _ = try makePeople()
        #expect(try await showsPeople(4))
        asked.whileChoosing = { records.close() }
        records.askToExportList()
        let model = try #require(exporting)
        await export(model)
        #expect(records.sheet == nil && written.isEmpty)
        // It never started building the file.
        #expect(model.step == .asking)
        #expect(!model.holdsRecords)
    }

    /// The whole app, with the real save panel, which would otherwise stay open over the lock screen.
    @Test(.timeLimit(.minutes(1)), arguments: [ExportModel.Content.list, .cards, .everything])
    func lockingClosesTheRealSavePanelAndWritesNothing(content: ExportModel.Content) async throws {
        let test = try TestApp()
        let records = try #require(test.model.records)
        _ = try records.records.create(.person, name: "Ada Placeholder")
        records.section = .kind(.person)
        #expect(try await eventually { records.rowsQuery == records.query && records.rows.count == 1 })
        switch content {
        case .list: records.askToExportList()
        case .cards: records.askToExportCards()
        case .everything: records.askToExportEverything()
        }
        guard case .exporting(let model) = records.sheet else { Issue.record("The sheet didn’t open."); return }
        #expect(model.content == content)
        records.runExport(model)
        #expect(try await eventually { test.model.panels.panel?.isVisible == true })
        let panel = try #require(test.model.panels.panel)
        panel.directoryURL = folder
        #expect(test.keyStore.reasons == [ExportModel.reason])
        let name = switch content {
        case .list: "Roster List 2"
        case .cards: "Roster Contacts 2"
        case .everything: "Roster 2"
        }
        #expect(panel.nameFieldStringValue.hasPrefix(name))
        #expect(panel.message == "This file isn’t encrypted. Anyone who can open it can read it.")
        test.model.lock(.menu)
        await model.work?.value
        #expect(!panel.isVisible && test.model.panels.panel == nil)
        #expect(records.sheet == nil && model.step == .asking && !model.holdsRecords)
        #expect(written.isEmpty)
    }

    @Test func lockingWhileTheFileIsBuiltWritesNothing() async throws {
        _ = try makePeople()
        // Runs as soon as the main thread is free, which is while the file is built.
        asked.whileChoosing = { Task { records.close() } }
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(model.step == .exporting)
        #expect(records.sheet == nil && written.isEmpty)
    }

    /// `Data.write` with `.atomic` would write a temporary file first.
    @Test func noOtherFileAppears() async throws {
        _ = try makePeople()
        let temporary = FileManager.default.temporaryDirectory
        func others() -> Set<String> {
            let found = FileManager.default.enumerator(at: temporary, includingPropertiesForKeys: nil)?.compactMap { ($0 as? URL)?.path } ?? []
            // Other tests' vaults come and go.
            return Set(found.filter { !$0.contains("/RosterTests-") })
        }
        let before = others()
        records.askToExportEverything()
        await export(try #require(exporting))
        #expect(written == ["export.csv"])
        #expect(others() == before)
    }

    /// Writing a temporary file first and moving it into place would need to change the folder. This one can't be.
    @Test func itWritesStraightIntoTheChosenFile() async throws {
        _ = try makePeople()
        let destination = try #require(asked.destination)
        try Data("old".utf8).write(to: destination)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(model.step == .done && model.complaint == nil)
        #expect(try Data(contentsOf: destination).starts(with: Data("{".utf8)))
    }

    @Test func aFileThatCantBeWrittenSaysSo() async throws {
        asked.destination = folder.appending(path: "Missing/export.json")
        records.askToExportEverything()
        let model = try #require(exporting)
        await export(model)
        #expect(model.step == .asking)
        #expect(model.complaint?.hasPrefix("Roster couldn’t write the file.") == true)
    }

    @Test func itLetsGoOfTheListWhenItCloses() async throws {
        _ = try makePeople()
        #expect(try await showsPeople(4))
        records.askToExportList()
        let model = try #require(exporting)
        #expect(model.holdsRecords)
        records.close()
        #expect(!model.holdsRecords)
    }

    // MARK: The sheet

    @Test func itWarnsAndCanBeDoneWithTheKeyboardAlone() async throws {
        _ = try makePeople()
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        #expect(try await showsPeople(4))
        records.askToExportList()
        #expect(try await eventually { window.shows("Export This List as CSV") && window.isEnabled("Export…") })
        #expect(window.shows("The file isn’t encrypted."))
        #expect(window.shows("4 records"))
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { window.shows("Exported 4 records.") && window.isEnabled("Done") })
        #expect(asked.reasons == ["export a file that isn’t encrypted"])
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { records.sheet == nil })
    }

    @Test func escapeCancels() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        records.askToExportEverything()
        #expect(try await eventually { window.shows("Export Everything as JSON") && window.isEnabled("Cancel") })
        #expect(window.shows("Roster can’t read it back in."))
        try await settle()
        try window.press(.escape)
        #expect(try await eventually { records.sheet == nil })
        #expect(asked.reasons.isEmpty && written.isEmpty)
    }

    /// Like when the disk fills up halfway.
    @Test func partOfAFileIsntLeftBehind() throws {
        struct Full: Error {}
        let url = folder.appending(path: "Roster.json"), model = ExportModel()
        model.finish(writing: Data("Jordan Example".utf8), to: url) { data, url in
            try data.prefix(6).write(to: url)
            throw Full()
        }
        #expect(written.isEmpty && model.step == .asking && model.complaint != nil)
        // A file that was there already isn't Roster's to take away.
        try Data("Drew's".utf8).write(to: url)
        model.finish(writing: Data(), to: url) { _, _ in throw Full() }
        #expect(written == ["Roster.json"])
    }
}
