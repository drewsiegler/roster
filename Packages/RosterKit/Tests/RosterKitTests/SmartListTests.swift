import Foundation
import Testing
@testable import RosterKit

struct SmartListTests {
    private let test: TestDatabase
    private var records: RecordRepository { test.records }
    /// Midnight in California, as January 15, 2027 begins.
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws { test = try TestDatabase() }

    private func names(_ list: SmartList, _ field: RecordField = .name, ascending: Bool = true) throws -> [String] {
        try records.rows(RecordQuery(smartList: list, sort: RecordSort(field: field, ascending: ascending))).map(\.name)
    }

    private func make(_ name: String, _ kind: RecordKind = .person, rank: Int? = nil, followUp: String? = nil, contact: String? = nil) throws -> String {
        let id = try records.create(kind, name: name).id
        if let rank { try records.setEngagement(rank, for: [id]) }
        if let followUp { try records.setFollowUp(FollowUp(on: followUp), for: [id]) }
        if let contact { try test.interactions.save(LogDraft(details: .init(occurredAt: contact), participants: [.record(id)])) }
        return id
    }

    private func archive(_ id: String) throws { try records.archive([id]) }

    @Test func followUpsAreOverdueOrDueWithinAWeek() throws {
        for (name, day) in [("Overdue", "2026-11-30"), ("Yesterday", "2027-01-14"), ("Today", "2027-01-15"), ("Week", "2027-01-22"), ("Later", "2027-01-23")] {
            _ = try make(name, name == "Week" ? .org : .person, followUp: day)
        }
        _ = try make("None")
        try archive(make("Archived", followUp: "2027-01-14"))
        #expect(try names(.followUps(today: "2027-01-15"), .followUpOn) == ["Overdue", "Yesterday", "Today", "Week"])
        // Whatever the filter says.
        #expect(try records.rows(RecordQuery(scope: .includingArchived, smartList: .followUps(today: "2027-01-15"))).count == 4)
        #expect(try records.rows(RecordQuery(overdueOn: "2027-01-15", sort: RecordSort(field: .followUpOn))).map(\.name) == ["Overdue", "Yesterday"])
    }

    /// The end of one year runs into the next.
    @Test func aWeekCrossesTheYear() throws {
        _ = try make("Week", followUp: "2027-01-04")
        _ = try make("Later", followUp: "2027-01-05")
        #expect(try names(.followUps(today: "2026-12-28")) == ["Week"])
    }

    @Test(.timeLimit(.minutes(1))) func theOverdueCountFollowsChanges() async throws {
        var updates = records.observeOverdueCount(today: "2027-01-15").makeAsyncIterator()
        #expect(try await updates.next() == 0)
        let id = try make("Overdue", followUp: "2027-01-14")
        #expect(try await updates.next() == 1)
        try archive(id)
        #expect(try await updates.next() == 0)
        try records.restore([id])
        #expect(try await updates.next() == 1)
        try records.setFollowUp(nil, for: [id])
        #expect(try await updates.next() == 0)
    }

    @Test func goingColdIsWhoShouldHaveHeardFromDrew() throws {
        // 90 days before January 15 is October 17, which starts at 7:00 UTC because of daylight saving time.
        let since = Timestamp.startOfDay(90, daysBefore: Self.now, in: TestDatabase.california)
        #expect(since == "2026-10-17T07:00:00.000Z")
        _ = try make("Just in time", rank: 3, contact: "2026-10-17T07:00:00.000Z")
        _ = try make("Just too late", rank: 3, contact: "2026-10-17T06:59:59.000Z")
        _ = try make("Long ago", rank: 5, contact: "2025-01-01T00:00:00.000Z")
        _ = try make("Never", rank: 4)
        _ = try make("Only a supporter", rank: 2)
        _ = try make("No level")
        _ = try make("An org", .org, rank: 5)
        try archive(make("Archived", rank: 5))
        #expect(try names(.goingCold(minimumRank: 3, since: since), .lastContact) == ["Never", "Long ago", "Just too late"])
        #expect(try names(.goingCold(minimumRank: 5, since: since)) == ["Long ago"])
    }

    @Test func aNoteDoesNotWarmAnyoneUp() throws {
        let id = try make("Sample", rank: 3)
        let list = SmartList.goingCold(minimumRank: 3, since: "2026-10-17T07:00:00.000Z")
        for (type, left) in [(InteractionType.note, ["Sample"]), (.call, [])] {
            try test.interactions.save(LogDraft(details: .init(type: type, occurredAt: "2027-01-14T00:00:00.000Z"), participants: [.record(id)]))
            #expect(try names(list) == left)
        }
    }

    @Test func recentIsChangedOrContacted() throws {
        for (name, changed, contact) in [
            ("Changed", "2027-01-10T00:00:00.000Z", nil), ("Contacted", "2020-01-01T00:00:00.000Z", "2027-01-12T00:00:00.000Z"),
            ("Edge", "2027-01-01T08:00:00.000Z", nil), ("Too old", "2027-01-01T07:59:59.000Z", "2026-12-30T00:00:00.000Z"),
        ] as [(String, String, String?)] {
            let id = try make(name, .org, contact: contact)
            try test.execute("UPDATE record SET updatedAt = ? WHERE id = ?", [changed, id])
        }
        try archive(make("Archived"))
        let since = Timestamp.startOfDay(14, daysBefore: Self.now, in: TestDatabase.california)
        #expect(since == "2027-01-01T08:00:00.000Z")
        // Whichever is later, the change or the contact.
        #expect(try names(.recent(since: since), .touchedAt, ascending: false) == ["Contacted", "Changed", "Edge"])
    }

    @Test func listsCanBeSearchedAndTagged() throws {
        let id = try make("Sample One", followUp: "2027-01-15")
        _ = try make("Sample Two", followUp: "2027-01-15")
        _ = try test.tags.add(["Housing"], to: [id])
        let tag = try #require(test.strings("SELECT id FROM tag").first)
        let list = SmartList.followUps(today: "2027-01-15")
        #expect(try records.rows(RecordQuery(searchText: "two", smartList: list)).map(\.name) == ["Sample Two"])
        #expect(try records.rows(RecordQuery(tagID: tag, smartList: list)).map(\.name) == ["Sample One"])
    }

    @Test func sheetsSeeTheFollowUpsThereAreNow() throws {
        let (with, without) = (try make("One", followUp: "2027-01-20"), try make("Two", .org))
        try archive(without)
        let found = try records.matches([with, without, "gone"])
        #expect(found.count == 2)
        #expect(found[with]?.match.name == "One" && found[with]?.followUp == FollowUp(on: "2027-01-20"))
        #expect(found[without]?.match.isArchived == true && found[without]?.followUp == nil)
    }

    @Test func clearingAFollowUpClearsItsNoteAndMovingItDoesNot() throws {
        let ids = [try make("One"), try make("Two")]
        let set = try records.setFollowUp(FollowUp(on: "2027-01-20", note: "Ask about tabling"), for: ids)
        _ = try records.moveFollowUp(to: "2027-02-01", for: [ids[0]])
        func shown() throws -> [[String?]] { try ids.map { let row = try records.record(id: $0)!.row; return [row.followUpOn, row.followUpNote] } }
        #expect(try shown() == [["2027-02-01", "Ask about tabling"], ["2027-01-20", "Ask about tabling"]])
        let cleared = try records.setFollowUp(nil, for: ids)
        #expect(try shown() == [[nil, nil], [nil, nil]])
        _ = try cleared.applied(to: test.database)
        #expect(try shown() == [["2027-02-01", "Ask about tabling"], ["2027-01-20", "Ask about tabling"]])
        // One of them moved since, so only the other goes back.
        _ = try set.applied(to: test.database)
        #expect(try shown() == [["2027-02-01", "Ask about tabling"], [nil, nil]])
        #expect(throws: RecordError.invalidValue) { try records.setFollowUp(FollowUp(on: "soon"), for: ids) }
        #expect(throws: RecordError.invalidValue) { try records.moveFollowUp(to: "2027-02-30", for: ids) }
    }
}
