import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// The Links section as it's drawn.
@MainActor
struct LinksSectionTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let org: String

    init() throws {
        vault = try TestVault()
        org = try vault.records.create(.org, name: "Sample Org").id
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            DetailView(records: records).frame(width: 340, height: 900)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private func window(showing id: String, of kind: RecordKind = .org) async throws -> TestWindow {
        records.section = .kind(kind)
        #expect(try await eventually { records.rows.contains { $0.id == id } })
        let window = TestWindow(Host(records: records))
        records.selection = [id]
        #expect(try await eventually { window.shows("Links") })
        return window
    }

    private func people(_ count: Int) throws -> [String] {
        try (1...count).map { try vault.records.create(.person, name: "Sample Person \($0)").id }
    }

    @Test func linksShowTheirLabelRoleAndPast() async throws {
        let people = try people(3)
        try vault.link([people[0]], .memberOf, org, LinkDetails(role: "co-chair"))
        try vault.link([people[1]], .worksAt, org)
        try vault.link([people[2]], .memberOf, org, LinkDetails(endedOn: "2020-01-01"))
        let window = try await window(showing: org)
        for text in ["members", "Sample Person 1 (co-chair)", "staff", "Sample Person 2", "Past (1)"] { #expect(window.shows(text), "\(text)") }
        #expect(!window.shows("Sample Person 3"))
        try window.click("Past (1)")
        #expect(try await eventually { window.shows("Sample Person 3") })
        window.close()
    }

    @Test func clickingALinkOpensIt() async throws {
        let people = try people(1)
        try vault.link(people, .memberOf, org)
        let window = try await window(showing: org)
        try window.click("Sample Person 1")
        #expect(records.detail?.id == people[0] && records.section == .kind(.person))
        #expect(try await eventually { window.shows("member of") })
        window.close()
    }

    @Test func aBigGroupStartsShort() async throws {
        try vault.link(try people(25), .memberOf, org)
        let window = try await window(showing: org)
        #expect(window.shows("Sample Person 20") && !window.shows("Sample Person 21"))
        try window.click("Show All 25")
        #expect(try await eventually { window.shows("Sample Person 25") })
        #expect(!window.shows("Show All"))
        window.close()
    }

    @Test func anOrgWithThousandsOfLinksOpensQuickly() async throws {
        try vault.link(try people(2_000), .memberOf, org)
        _ = try vault.records.create(.org, name: "Empty Org")
        let window = try await window(showing: org)
        records.selection = []
        window.window.layoutIfNeeded()
        let start = ContinuousClock.now
        records.selection = [org]
        try await Task.sleep(for: .milliseconds(1))
        window.window.layoutIfNeeded()
        window.window.displayIfNeeded()
        let took = ContinuousClock.now - start
        #expect(window.shows("Show All 2,000"))
        #expect(took < .milliseconds(600), "\(took)")
        window.close()
    }

    @Test func onAnEventLinksComeBeforeTheFields() async throws {
        let event = try vault.records.create(.event, name: "Sample Event").id
        try vault.link(try people(1), .attended, event)
        let window = try await window(showing: event, of: .event)
        let texts = window.texts
        let links = try #require(texts.firstIndex { $0.contains("attendees") }), field = try #require(texts.firstIndex { $0.contains("Category") })
        #expect(links < field)
        window.close()
    }

    @Test func aLinkIsEditedWithTheKeyboard() async throws {
        try vault.link(try people(1), .memberOf, org)
        let window = try await window(showing: org)
        records.sheet = .editLink(records.links[0])
        #expect(try await eventually { window.window.attachedSheet?.firstResponder is NSTextView })
        #expect(window.shows("members: Sample Person 1"))
        try window.type("treasurer")
        try window.press(.enter)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(window.shows("Sample Person 1 (treasurer)"))
        window.close()
    }

    @Test func aBadDateKeepsTheSheetOpen() async throws {
        try vault.link(try people(1), .memberOf, org)
        let window = try await window(showing: org)
        records.sheet = .editLink(records.links[0])
        #expect(try await eventually { window.window.attachedSheet?.firstResponder is NSTextView })
        try window.press(.tab)
        try window.type("someday")
        // Typing clears a complaint, a moment later.
        try await Task.sleep(for: .milliseconds(50))
        try window.press(.enter)
        #expect(try await eventually { window.shows("Type a date like") })
        #expect(window.window.attachedSheet != nil)
        try window.press(.escape)
        #expect(try await eventually { window.window.attachedSheet == nil })
        #expect(records.links[0].details == LinkDetails())
        window.close()
    }
}
