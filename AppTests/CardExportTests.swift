import AppKit
import OSLog
import RosterKit
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Roster

/// File → Export vCards…, which writes contact cards for other people or apps to read.
@MainActor
struct CardExportTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let asked = Asked()
    private let folder: URL

    @MainActor private final class Asked {
        var reasons: [String] = []
        var names: [String] = []
        var types: [UTType] = []
        var allows = true
        var destination: URL?
        var whileChoosing: () -> Void = {}
    }

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
        folder = vault.folder.appending(path: "Exports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let asked = asked
        asked.destination = folder.appending(path: "cards.vcf")
        records.confirmPresence = { reason in
            asked.reasons.append(reason)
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
    private var written: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    private func export(_ model: ExportModel) async {
        records.runExport(model)
        await model.work?.value
    }

    private func cards() throws -> String { String(decoding: try Data(contentsOf: try #require(asked.destination)), as: UTF8.self) }

    private func names(in cards: String) -> [String] {
        cards.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("FN:") }.map { String($0.dropFirst(3)) }
    }

    private func shows(_ section: RecordsModel.Section, _ count: Int) async throws -> Bool {
        records.section = section
        return try await eventually { records.rowsQuery == records.query && records.rows.count == count }
    }

    /// Three people and an org, all tagged "housing". Ada has notes and a pronoun.
    private func makeRecords() async throws -> (ada: String, ben: String, cleo: String, works: String, tag: String) {
        let ada = try vault.records.create(.person, name: "Ada Placeholder").id
        let ben = try vault.records.create(.person, name: "Ben Placeholder").id
        let cleo = try vault.records.create(.person, name: "Cleo Example").id
        let works = try vault.records.create(.org, name: "Example Works").id
        try vault.records.setText("ada@example.org", of: .email, for: [ada])
        try vault.records.setText("xe/xem", of: .pronouns, for: [ada])
        _ = try vault.records.setNotes("Private words", for: ada)
        try vault.tags.add(["housing"], to: [ada, ben, cleo, works])
        #expect(try await eventually { records.tags.count == 1 })
        return (ada, ben, cleo, works, try #require(records.tags.first).id)
    }

    // MARK: Who

    @Test func withNobodySelectedItsEveryoneInThePeopleListAsItShows() async throws {
        _ = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        records.searchText = "placeholder"
        records.sort = RecordSort(column: .field(.name), ascending: false)
        #expect(try await eventually { records.rowsQuery == records.query && records.rows.count == 2 })
        records.askToExportCards()
        let model = try #require(exporting)
        await export(model)
        #expect(model.step == .done && model.exported == 2)
        #expect(names(in: try cards()) == ["Ben Placeholder", "Ada Placeholder"])
        #expect(try cards().contains("ada@example.org"))
    }

    @Test func itsOnlyTheSelectedPeople() async throws {
        let made = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        records.selection = [made.cleo]
        records.askToExportCards()
        let model = try #require(exporting)
        #expect(model.count == 1 && model.contentsText.contains("a contact card for 1 person"))
        await export(model)
        #expect(names(in: try cards()) == ["Cleo Example"])
        #expect(model.doneText == "Exported 1 contact card.")
    }

    @Test func itSaysHowManyPeople() async throws {
        _ = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        records.askToExportCards()
        let model = try #require(exporting)
        #expect(model.contentsText.contains("contact cards for 3 people"))
        #expect(!model.contentsText.contains("selected record"))
        #expect(model.contentsText.contains("Tags, engagement, stances, follow-ups, your columns and the log are left out."))
        await export(model)
        #expect(model.doneText == "Exported 3 contact cards.")
    }

    @Test func orgsInTheSelectionAreLeftOutAndItSaysSo() async throws {
        let made = try await makeRecords()
        #expect(try await shows(.tag(made.tag), 4))
        records.selection = [made.ada, made.works]
        records.askToExportCards()
        let model = try #require(exporting)
        #expect(model.count == 1)
        #expect(model.contentsText.contains("1 selected record isn’t a person, so it’s left out."))
        await export(model)
        #expect(names(in: try cards()) == ["Ada Placeholder"])
    }

    @Test func withNoPeopleThereIsNothingToExport() async throws {
        #expect(try await shows(.kind(.person), 0))
        #expect(!records.canExportCards)
        let made = try await makeRecords()
        #expect(try await eventually { records.rows.count == 3 })
        #expect(records.canExportCards)
        // Only the People list exports everyone. Anywhere else, Drew picks who.
        #expect(try await shows(.tag(made.tag), 4))
        #expect(!records.canExportCards)
        records.askToExportCards()
        #expect(records.sheet == nil)
        #expect(try await shows(.kind(.org), 1))
        records.selection = [made.works]
        #expect(!records.canExportCards)
    }

    // MARK: Notes

    @Test func notesStartUntickedEveryTime() async throws {
        let made = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        records.selection = [made.ada]
        records.askToExportCards()
        let first = try #require(exporting)
        #expect(!first.includesNotes)
        await export(first)
        let quiet = try cards()
        #expect(!quiet.contains("Private words") && !quiet.contains("xe/xem"))
        records.sheet = nil
        records.askToExportCards()
        let second = try #require(exporting)
        second.includesNotes = true
        await export(second)
        let noted = try cards()
        #expect(noted.contains("NOTE:Private words") && !noted.contains("xe/xem"))
        records.sheet = nil
        records.askToExportCards()
        #expect(exporting?.includesNotes == false)
    }

    // MARK: Safety

    @Test func itNeedsTouchID() async throws {
        _ = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        asked.allows = false
        records.askToExportCards()
        let model = try #require(exporting)
        await export(model)
        #expect(asked.reasons == [ExportModel.reason] && asked.names.isEmpty && written.isEmpty)
        #expect(model.step == .asking)
    }

    @Test func lockingWritesNothingAndForgetsWho() async throws {
        _ = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        asked.whileChoosing = { records.close() }
        records.askToExportCards()
        let model = try #require(exporting)
        #expect(model.holdsRecords)
        await export(model)
        #expect(asked.names.count == 1 && records.sheet == nil && written.isEmpty)
        // It never started building the file.
        #expect(model.step == .asking)
        #expect(!model.holdsRecords)
    }

    @Test func theFileNameAndTheLogHaveNoNames() async throws {
        let made = try await makeRecords()
        #expect(try await shows(.kind(.person), 3))
        records.selection = [made.ada]
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let start = store.position(date: .now)
        records.askToExportCards()
        await export(try #require(exporting))
        #expect(asked.names == ["Roster Contacts \(records.today).vcf"] && asked.types == [.vCard])
        let lines = try store.getEntries(at: start, matching: NSPredicate(format: "category == 'export'")).compactMap { $0 as? OSLogEntryLog }
        #expect(lines.contains { $0.composedMessage == "Exported contact cards." && $0.level == .notice })
        #expect(!lines.contains { $0.composedMessage.contains("Ada") || $0.composedMessage.contains(made.ada) })
    }

    // MARK: The sheet

    @Test func itCanBeDoneWithTheKeyboardAlone() async throws {
        let made = try await makeRecords()
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        #expect(try await shows(.kind(.person), 3))
        records.selection = [made.ada]
        records.askToExportCards()
        #expect(try await eventually { window.shows("Export vCards") && window.isEnabled("Export…") })
        #expect(window.shows("The file isn’t encrypted.") && window.shows("Include notes"))
        #expect(!window.shows("Notes can be private"))
        try await Task.sleep(for: .milliseconds(150))
        let model = try #require(exporting)
        for _ in 0..<4 where !model.includesNotes {
            try window.press(.tab)
            try await Task.sleep(for: .milliseconds(100))
            try window.press(.space)
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.includesNotes)
        #expect(try await eventually { window.shows("Notes can be private, and a merge or an import may have added old values to them.") })
        try window.press(.enter)
        #expect(try await eventually { window.shows("Exported 1 contact card.") })
        #expect(try cards().contains("NOTE:Private words"))
    }
}
