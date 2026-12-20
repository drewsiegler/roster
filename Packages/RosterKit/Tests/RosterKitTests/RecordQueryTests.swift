import Foundation
import Testing
@testable import RosterKit

struct RecordQueryTests {
    private let test: TestDatabase
    private var records: RecordRepository { test.records }

    init() throws {
        test = try TestDatabase()
    }

    private func names(_ query: RecordQuery) throws -> [String] {
        try records.rows(query).map(\.name)
    }

    private func both(_ field: RecordField, _ kind: RecordKind) throws -> (up: [String], down: [String]) {
        (try names(RecordQuery(kind: kind, sort: RecordSort(field: field, ascending: true))),
         try names(RecordQuery(kind: kind, sort: RecordSort(field: field, ascending: false))))
    }

    @Test func filtersByKindAndScope() throws {
        _ = try records.create(.person, name: "Active")
        let archived = try records.create(.person, name: "Archived")
        _ = try records.create(.org, name: "Org")
        try records.archive([archived.id])
        #expect(try names(RecordQuery(kind: .person)) == ["Active"])
        #expect(try names(RecordQuery(kind: .person, scope: .includingArchived)) == ["Active", "Archived"])
        #expect(try names(RecordQuery(scope: .archivedOnly)) == ["Archived"])
        #expect(try names(RecordQuery()) == ["Active", "Org"])
    }

    @Test func filtersByTagAndEngagementTogetherWithSearch() throws {
        var ids: [String] = []
        for (index, name) in ["Sample A", "Sample B", "Sample C", "Other D"].enumerated() {
            let record = try records.create(.org, name: name)
            ids.append(record.id)
            try records.setEngagement([nil, 2, 4, 4][index], for: [record.id])
        }
        try test.execute("INSERT INTO tag (id, name) VALUES ('t1', 'Housing')")
        for id in [ids[0], ids[2], ids[3]] { try test.execute("INSERT INTO recordTag VALUES (?, 't1')", [id]) }
        #expect(try names(RecordQuery(kind: .org, tagID: "t1")) == ["Other D", "Sample A", "Sample C"])
        #expect(try names(RecordQuery(kind: .org, engagement: .atLeast(2))) == ["Other D", "Sample B", "Sample C"])
        #expect(try names(RecordQuery(kind: .org, searchText: "sample", tagID: "t1", engagement: .atLeast(3))) == ["Sample C"])
    }

    @Test func sortsNamesTheWayPeopleDo() throws {
        for name in ["ward 10", "Ward 9", "Élan", "Zeta", "eden"] { _ = try records.create(.place, name: name) }
        let order = try both(.name, .place)
        #expect(order.up == ["eden", "Élan", "ward 9".capitalized, "ward 10", "Zeta"])
        #expect(order.down == order.up.reversed())
    }

    @Test func nameUsesTheSortNameWhenThereIsOne() throws {
        let jordan = try records.create(.person, name: "Jordan Adams")
        _ = try records.create(.person, name: "Casey")
        try records.setText("Adams, Jordan", of: .sortName, for: [jordan.id])
        #expect(try both(.name, .person).up == ["Jordan Adams", "Casey"])
    }

    @Test func blanksComeLastBothWays() throws {
        for (name, email, date) in [("One", "b@example.org", "2026-01-02"), ("Two", nil, nil), ("Three", "a@example.org", "2026-01-10")] as [(String, String?, String?)] {
            let org = try records.create(.org, name: name)
            try records.setText(email, of: .email, for: [org.id])
            let campaign = try records.create(.campaign, name: name)
            try records.setText(date, of: .startsAt, for: [campaign.id])
        }
        #expect(try both(.email, .org) == (["Three", "One", "Two"], ["One", "Three", "Two"]))
        #expect(try both(.startsAt, .campaign) == (["One", "Three", "Two"], ["Three", "One", "Two"]))
    }

    @Test func orgsWithNoLevelSortBetweenTheLadders() throws {
        for (name, rank) in [("Partner", 3), ("None", nil), ("Adversary", -3), ("Aware", 1), ("Wary", -1)] as [(String, Int?)] {
            try records.setEngagement(rank, for: [try records.create(.org, name: name).id])
        }
        let order = try both(.engagement, .org)
        #expect(order.up == ["Adversary", "Wary", "None", "Aware", "Partner"])
        #expect(order.down == order.up.reversed())
    }

    @Test(arguments: RecordField.allCases)
    func everyFieldCanBeSortedBy(field: RecordField) throws {
        for name in ["B", "A"] { _ = try records.create(.org, name: name) }
        for ascending in [true, false] {
            // With nothing to tell them apart, records stay in name order.
            let rows = try names(RecordQuery(sort: RecordSort(field: field, ascending: ascending)))
            #expect(rows.count == 2)
            if field != .name { #expect(rows == ["A", "B"]) }
        }
    }

    @Test func rowsListTheirTagsAlphabetically() throws {
        let record = try records.create(.person, name: "Sample")
        try test.execute("INSERT INTO tag (id, name, color) VALUES ('t1', 'transit', 'blue'), ('t2', 'Housing', NULL)")
        try test.execute("INSERT INTO recordTag VALUES (?, 't1'), (?, 't2')", [record.id, record.id])
        #expect(try records.rows(RecordQuery()).first?.tags == [Tag(id: "t2", name: "Housing"), Tag(id: "t1", name: "transit", color: "blue")])
    }
}
