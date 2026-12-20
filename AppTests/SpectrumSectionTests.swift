import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// The counts in an issue's detail column, and the way into its Spectrum.
@MainActor
struct SpectrumSectionTests {
    private let vault: TestVault
    private let records: RecordsModel
    private let window: TestWindow
    private let ada: String, ben: String, rent: String

    init() async throws {
        vault = try TestVault()
        (ada, ben) = (try vault.records.create(.person, name: "Ada").id, try vault.records.create(.person, name: "Ben").id)
        rent = try vault.records.create(.issue, name: "Rent").id
        try vault.stances.set(.ally, on: rent, for: [ada])
        records = RecordsModel(database: vault.database)
        window = TestWindow(DetailView(records: records).frame(width: 340, height: 1100))
        records.section = .kind(.issue)
        records.selection = [rent]
    }

    @Test func theCountsKeepUp() async throws {
        #expect(try await eventually { records.stanceCounts == [.ally: 1] && window.shows("Open Spectrum") })
        for level in StanceLevel.allCases { #expect(window.shows(level.title)) }
        #expect(window.shows("Unknown") && !window.shows("Stances"))
        try vault.link([ben], .relatedTo, rent)
        #expect(try await eventually { records.stanceCounts == [.ally: 1, nil: 1] })
        try vault.stances.set(.opponent, on: rent, for: [ada, ben])
        #expect(try await eventually { records.stanceCounts == [.opponent: 2] })
        // Nobody else has one.
        records.section = .kind(.person)
        records.selection = [ada]
        #expect(records.stanceCounts == nil)
        #expect(try await eventually { window.shows("Stances") && !window.shows("Open Spectrum") })
        window.close()
    }

    @Test func theButtonOpensIt() async throws {
        #expect(try await eventually { window.shows("Open Spectrum") })
        try window.click("Open Spectrum")
        #expect(records.section == .spectrum(rent) && records.selection.isEmpty)
        records.goBack()
        #expect(records.section == .kind(.issue) && records.selection == [rent])
        window.close()
    }

    @Test func closingEmptiesThem() async throws {
        #expect(try await eventually { records.stanceCounts != nil })
        records.close()
        #expect(records.stanceCounts == nil)
        window.close()
    }
}
