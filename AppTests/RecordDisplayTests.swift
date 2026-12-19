import Foundation
import RosterKit
import Testing
@testable import Roster

@MainActor
struct RecordDisplayTests {
    private let vault: TestVault
    private let locale = Locale(identifier: "en_US")
    private let zone = TimeZone(identifier: "America/Los_Angeles")!

    init() throws {
        vault = try TestVault()
    }

    private func display(_ id: String, _ field: RecordField) throws -> String {
        let records = vault.records
        let row = try #require(try records.record(id: id)).row
        let levels = [RecordKind.org: try records.engagementLevels(for: .org)]
        // macOS puts a narrow space before AM and PM.
        return row.display(field, levels: levels, locale: locale, zone: zone).replacing("\u{202F}", with: " ")
    }

    @Test func eventsShowTheLocalTimeAndCampaignsTheStoredDay() throws {
        let event = try vault.records.create(.event, name: "Sample")
        try vault.records.setText("2026-12-20T02:30:00.000Z", of: .startsAt, for: [event.id])
        #expect(try display(event.id, .startsAt) == "Dec 19, 2026 at 6:30 PM")
        let campaign = try vault.records.create(.campaign, name: "Sample")
        try vault.records.setText("2026-12-20", of: .startsAt, for: [campaign.id])
        #expect(try display(campaign.id, .startsAt) == "Dec 20, 2026")
    }

    @Test func wordsAreReadable() throws {
        let org = try vault.records.create(.org, name: "Sample")
        #expect(try display(org.id, .engagement) == "")
        try vault.records.setEngagement(-3, for: [org.id])
        #expect(try display(org.id, .engagement) == "Adversary")
        #expect(try display(org.id, .kind) == "Org")
        #expect(try display(org.id, .name) == "Sample")
        #expect(try display(org.id, .email) == "")
        let campaign = try vault.records.create(.campaign, name: "Sample")
        try vault.records.setText("won", of: .status, for: [campaign.id])
        #expect(try display(campaign.id, .status) == "Won")
    }

    @Test func everyFieldAndKindHasAName() {
        for field in RecordField.allCases { #expect(!field.title.isEmpty, "\(field)") }
        #expect(RecordKind.allCases.map(\.plural) == ["People", "Orgs", "Campaigns", "Events", "Places", "Issues"])
    }
}
