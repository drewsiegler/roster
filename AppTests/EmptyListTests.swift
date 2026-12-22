import Foundation
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// A list with nothing in it says what goes there, and how to add it.
@MainActor
struct EmptyListTests {
    private func window(_ section: RecordsModel.Section) -> TestWindow {
        TestWindow(EmptyListView(section: section).frame(width: 560, height: 320))
    }

    @Test func theFirstPeopleListOffersThreeWaysToStart() async throws {
        let app = try TestApp()
        let records = try #require(app.model.records)
        let window = TestWindow(RecordListView(records: records).environment(app.model).frame(width: 800, height: 500))
        defer { window.close() }
        #expect(try await eventually { window.shows("No people yet") })
        for button in ["New Person", "Import CSV…", "Import vCards…"] { #expect(window.isEnabled(button), "\(button)") }
        for shortcut in ["⌘N", "⌘L", "⌘K"] { #expect(window.shows(shortcut), "\(shortcut)") }
    }

    @Test func newPersonAddsOne() async throws {
        let app = try TestApp()
        let records = try #require(app.model.records)
        let window = TestWindow(RecordListView(records: records).environment(app.model).frame(width: 800, height: 500))
        defer { window.close() }
        #expect(try await eventually { window.isEnabled("New Person") })
        try window.click("New Person")
        #expect(try await eventually { records.rows.count == 1 && records.rows[0].kind == .person })
        #expect(try await eventually { !window.shows("No people yet") })
    }

    @Test(arguments: [("Import CSV…", "people.csv", "Name\nSample Person\n"), ("Import vCards…", "people.vcf", "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Sample Person\r\nEND:VCARD\r\n")])
    func theImportButtonsOpenTheImportSheet(button: String, name: String, contents: String) async throws {
        let app = try TestApp()
        let records = try #require(app.model.records)
        let file = app.folder.appending(path: name)
        try Data(contents.utf8).write(to: file)
        app.model.panels.chooseSpreadsheet = { file }
        app.model.panels.chooseCards = { [file] }
        let window = TestWindow(RecordListView(records: records).environment(app.model).frame(width: 800, height: 500))
        defer { window.close() }
        #expect(try await eventually { window.isEnabled(button) })
        try window.click(button)
        #expect(try await eventually { if case .importing = records.sheet { true } else { false } })
    }

    @Test(arguments: [
        (RecordKind.org, "Groups, agencies and businesses go here."),
        (.campaign, "What you’re organizing toward goes here"),
        (.event, "Meetings, hearings and actions go here."),
        (.place, "Districts, neighborhoods and cities go here."),
        (.issue, "What people take sides on goes here"),
    ])
    func eachKindSaysWhatGoesThere(kind: RecordKind, what: String) async throws {
        let window = window(.kind(kind))
        defer { window.close() }
        #expect(try await eventually { window.shows(what) })
        #expect(window.shows("Press ⌘N to add one"))
    }

    @Test func theArchiveSaysHowRecordsGetThere() async throws {
        let window = window(.archive)
        defer { window.close() }
        #expect(try await eventually { window.shows("Archived records wait here, out of your other lists.") })
        #expect(window.shows("choose Archive from the Records menu"))
    }

    @Test func aTagSaysHowToAddIt() async throws {
        let window = window(.tag("any"))
        defer { window.close() }
        #expect(try await eventually { window.shows("No records have this tag") })
        #expect(window.shows("choose Add Tags… from the Records menu"))
    }
}
