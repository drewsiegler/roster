import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Going Cold and Recently Touched. `FollowUpTests` has the third one.
@MainActor
struct SmartListViewTests {
    private final class Clock { var now = Date.now }

    private let vault: TestVault
    private let records: RecordsModel
    private let clock = Clock()
    private let center = NotificationCenter()

    init() throws {
        vault = try TestVault()
        let clock = clock
        records = RecordsModel(database: vault.database, center: center) { clock.now }
    }

    private func add(_ kind: RecordKind, _ names: String...) throws -> [String] {
        try names.map { try vault.records.create(kind, name: $0).id }
    }

    private func date(daysAgo days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: clock.now)! }

    private func log(_ type: InteractionType = .call, with ids: [String], daysAgo days: Int = 0) throws {
        _ = try vault.interactions.save(LogDraft(
            details: .init(type: type, occurredAt: Timestamp.string(from: date(daysAgo: days)), summary: "", body: ""), participants: ids.map { .record($0) }))
    }

    private func open(_ section: RecordsModel.Section, _ names: [String]) async throws {
        records.section = section
        #expect(try await eventually { records.rowsSection == section && records.rows.map(\.name) == names }, "\(records.rows.map(\.name))")
    }

    private func shown(_ section: RecordsModel.Section) -> [String] {
        section.layout(saved: nil).columns.filter(\.isVisible).map(\.id.rawValue)
    }

    // MARK: Going Cold

    @Test func goingColdStartsWithWhoWaitedLongest() async throws {
        let people = try add(.person, "A While", "Never", "Longest", "Lately", "Supporter")
        _ = try vault.records.setEngagement(3, for: Array(people[0...3]))
        _ = try vault.records.setEngagement(2, for: [people[4]])
        try log(with: [people[0]], daysAgo: 100)
        try log(with: [people[2]], daysAgo: 400)
        try log(with: [people[3]], daysAgo: 3)
        try await open(.goingCold, ["Never", "Longest", "A While"])
        #expect(shown(.goingCold) == ["name", "engagement", "lastContact", "followUpOn", "email", "phone"])
        #expect(records.sort == RecordSort(field: .lastContact) && !records.hasFilters)

        records.searchText = "long"
        #expect(try await eventually { records.rows.map(\.name) == ["Longest"] })
        #expect(records.hasFilters)
        records.clearFilters()
        #expect(try await eventually { records.rows.count == 3 })
    }

    @Test func aCallTakesSomeoneOffAndANoteDoesNot() async throws {
        let person = try add(.person, "Sample Person")
        _ = try vault.records.setEngagement(4, for: person)
        try await open(.goingCold, ["Sample Person"])
        records.selection = Set(person)
        records.log(with: person)
        guard case .log(let note) = records.sheet else { return #expect(Bool(false)) }
        note.type = .note
        #expect(records.save(note))
        records.sheet = nil
        try await Task.sleep(for: .milliseconds(200))
        #expect(records.rows.count == 1)
        records.log(with: person)
        guard case .log(let call) = records.sheet else { return #expect(Bool(false)) }
        call.type = .call
        #expect(records.save(call))
        records.sheet = nil
        #expect(try await eventually { records.rows.isEmpty })
        // It stays open, so Drew can see what was just logged.
        #expect(records.detail?.id == person[0] && records.activity.count == 2)
    }

    @Test func anEmptyGoingColdSaysItsRule() async throws {
        try await open(.goingCold, [])
        records.goingCold = GoingCold(minimumRank: 4, days: 30)
        let window = TestWindow(RecordListView(records: records).frame(width: 900, height: 400))
        #expect(try await eventually {
            window.shows("Nobody is going cold") && window.shows("People at Leader or above show up here after 30 days without contact.")
        }, "\(window.texts)")
        window.close()
    }

    /// Nobody goes cold overnight unless the day changes.
    @Test func goingColdCatchesUpWithTheDay() async throws {
        let person = try add(.person, "Sample Person")
        _ = try vault.records.setEngagement(3, for: person)
        try log(with: person, daysAgo: 90)
        try await open(.goingCold, [])
        clock.now = Calendar.current.date(byAdding: .day, value: 1, to: clock.now)!
        center.post(name: .NSCalendarDayChanged, object: nil)
        #expect(try await eventually { records.rows.count == 1 })
        #expect(!records.hasFilters)
    }

    // MARK: Recently Touched

    @Test func recentlyTouchedStartsWithTheLatest() async throws {
        let old = try add(.org, "Old")
        try vault.age(old, to: date(daysAgo: 60))
        let people = try add(.person, "Edited", "Contacted")
        try vault.age(people, to: date(daysAgo: 60))
        try vault.age([people[0]], to: date(daysAgo: 5))
        try log(with: [people[1]], daysAgo: 2)
        try await open(.recent, ["Contacted", "Edited"])
        #expect(shown(.recent) == ["name", "kind", "touchedAt", "lastContact", "tags"])
        #expect(records.sort == RecordSort(field: .touchedAt, ascending: false) && !records.hasFilters)
        // Only this list can be in that order.
        #expect(!RecordsModel.Section.kind(.person).layout(saved: nil).columns.contains { $0.id == .field(.touchedAt) })
    }

    @Test func anEmptyRecentlyTouchedSaysItsRule() async throws {
        try await open(.recent, [])
        let window = TestWindow(RecordListView(records: records).frame(width: 900, height: 400))
        #expect(try await eventually { window.shows("Nothing touched lately") && window.shows("in the last 14 days") }, "\(window.texts)")
        window.close()
    }

    // MARK: All of them

    @Test func eachListKeepsItsOwnOrder() async throws {
        records.section = .goingCold
        records.sort = RecordSort(field: .email, ascending: false)
        records.setColumn(.phone, isVisible: false)
        records.section = .recent
        #expect(records.sort == RecordSort(field: .touchedAt, ascending: false))
        records.section = .followUps
        #expect(records.sort == RecordSort(field: .followUpOn))
        records.section = .goingCold
        #expect(records.sort == RecordSort(field: .email, ascending: false))
        #expect(!records.layout.columns.contains { $0.id == .field(.phone) && $0.isVisible })
    }

    /// None of them ever has anything from the Archive, so there's nothing to include.
    @Test func archivedRecordsAreNotOffered() async throws {
        let window = TestWindow(RecordListView(records: records).frame(width: 900, height: 400))
        #expect(try await eventually { window.shows("Include Archived") })
        for section in [RecordsModel.Section.followUps, .goingCold, .recent] {
            records.section = section
            #expect(try await eventually { window.shows("Overdue Follow-up") && !window.shows("Include Archived") })
        }
        window.close()
    }

    @Test func aNewRecordFromOneIsAPerson() async throws {
        try await open(.goingCold, [])
        records.newRecord()
        #expect(records.section == .kind(.person) && records.detail?.kind == .person)
    }
}
