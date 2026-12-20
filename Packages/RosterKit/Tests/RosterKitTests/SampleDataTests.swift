import Foundation
import Testing
@testable import RosterKit

struct SampleDataTests {
    /// Lists read tags and last contact a different way than one record does.
    @Test func longAndShortListsAgree() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 600, into: test.database)
        let rows = try test.records.rows(RecordQuery(needsLastContact: true))
        for row in rows.prefix(40) { #expect(try test.records.record(id: row.id)?.row == row) }
        #expect(rows.prefix(40).contains { $0.tags.count > 1 })
    }

    @Test func sampleDataIsObviouslyFakeAndCoversEveryKind() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 200, into: test.database)
        let rows = try test.records.rows(RecordQuery())
        #expect(rows.count == 200)
        #expect(Set(rows.map(\.kind)) == Set(RecordKind.allCases))
        #expect(rows.allSatisfy { $0.name.hasPrefix("Sample ") })
        #expect(rows.compactMap(\.email).allSatisfy { $0.hasSuffix("@example.org") })
        #expect(rows.compactMap(\.phone).allSatisfy { $0.hasPrefix("555-01") && $0.count == 8 })
        #expect(rows.compactMap(\.website).allSatisfy { $0.hasPrefix("https://example.org/") })
        #expect(rows.contains { !$0.tags.isEmpty })
        #expect(rows.contains { ($0.engagementRank ?? 0) < 0 })
        #expect(try test.records.rows(RecordQuery(searchText: "zanzibar")).count == 1)
        for row in rows where row.startsAt != nil {
            let start = row.startsAt!
            #expect(row.kind == .campaign ? Timestamp.isDay(start) : Timestamp.date(from: start) != nil)
        }
        let links = try rows.flatMap { try test.links.links(of: $0.id) }
        #expect(Set(links.map(\.label.text)).isSuperset(of: ["member of", "members", "knows", "attended"]))
        #expect(links.contains { $0.details.role != nil } && links.contains { !$0.details.isCurrent })
        #expect(rows.contains { $0.followUpOn != nil && $0.followUpNote != nil })
        let entries = try rows.flatMap { try test.interactions.interactions(of: $0.id) }
        #expect(entries.contains { $0.participants.count > 20 } && entries.allSatisfy { $0.details.summary.hasPrefix("Sample: ") })
        // Generating twice adds more records and reuses the tags.
        try SampleData.generate(count: 20, into: test.database)
        #expect(try test.count("record") == 220)
        #expect(try test.count("tag") == 20)
    }
}
