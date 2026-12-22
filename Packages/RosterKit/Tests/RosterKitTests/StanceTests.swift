import Foundation
import Testing
@testable import RosterKit

struct StanceTests {
    private let test: TestDatabase
    private let ada: String, ben: String, org: String, rent: String, transit: String
    private var stances: StanceRepository { test.stances }
    private let today = "2027-01-15"

    init() throws {
        test = try TestDatabase()
        (ada, ben) = (try test.records.create(.person, name: "Ada").id, try test.records.create(.person, name: "Ben").id)
        org = try test.records.create(.org, name: "Example Org").id
        (rent, transit) = (try test.records.create(.issue, name: "Rent").id, try test.records.create(.issue, name: "Transit").id)
        test.advanceClock()
    }

    private func current(_ id: String, on issue: String? = nil) throws -> StanceLevel? { try stances.current(on: issue ?? rent)[id] }
    private func levels(_ id: String) throws -> [StanceLevel] { try stances.history(of: id).map(\.level) }

    // MARK: Setting

    @Test func aChangeAddsToTheHistory() throws {
        #expect(try current(ada) == nil)
        try stances.set(.neutral, on: rent, for: [ada])
        test.advanceClock()
        try stances.set(.ally, on: rent, for: [ada], note: "  Signed the\nletter ")
        #expect(try current(ada) == .ally)
        let history = try stances.history(of: ada)
        #expect(history.map(\.level) == [.ally, .neutral])
        #expect(history.map(\.note) == ["Signed the\nletter", nil])
        #expect(history.allSatisfy { $0.recordID == ada && $0.issue.name == "Rent" && $0.issue.kind == .issue && $0.recordedOn == today })
        #expect(history[0].createdAt > history[1].createdAt)
        #expect(try current(ben) == nil && current(ada, on: transit) == nil)
    }

    @Test func manyAtOnce() throws {
        let change = try stances.set(.opponent, on: rent, for: [ada, ben, org, ada])
        #expect(change.recordIDs == [ada, ben, org])
        #expect(try stances.current(on: rent) == [ada: .opponent, ben: .opponent, org: .opponent])
        #expect(try test.count("stance") == 3)
    }

    @Test func theStanceSomeoneHasDoesNothingWithoutANote() throws {
        try stances.set(.ally, on: rent, for: [ada])
        let change = try stances.set(.ally, on: rent, for: [ada, ben], note: "  ")
        #expect(change.recordIDs == [ben])
        #expect(try stances.set(.ally, on: rent, for: [ada, ben]).isEmpty)
        #expect(try levels(ada) == [.ally])
        try stances.set(.ally, on: rent, for: [ada], note: "Still with us")
        #expect(try levels(ada) == [.ally, .ally])
    }

    @Test func theDateDecidesWhichOneIsCurrent() throws {
        try stances.set(.ally, on: rent, for: [ada])
        test.advanceClock()
        // Found out later about something from before.
        try stances.set(.opponent, on: rent, for: [ada], day: "2026-11-02")
        #expect(try current(ada) == .ally)
        #expect(try stances.history(of: ada).map(\.recordedOn) == [today, "2026-11-02"])
        // They were an opponent by then, so this adds nothing.
        #expect(try stances.set(.opponent, on: rent, for: [ada], day: "2026-12-01").isEmpty)
        // And an ally today, but not on that day.
        #expect(try !stances.set(.ally, on: rent, for: [ada], day: "2026-12-20").isEmpty)
        #expect(try levels(ada) == [.ally, .ally, .opponent])
    }

    /// Even within the same thousandth of a second.
    @Test func theLastOfTwoOnOneDayIsCurrent() throws {
        for level in [StanceLevel.ally, .opponent, .activeAlly] { try stances.set(level, on: rent, for: [ada]) }
        #expect(try current(ada) == .activeAlly)
        #expect(try levels(ada) == [.activeAlly, .opponent, .ally])
    }

    @Test func whatIsRefused() throws {
        #expect(throws: StanceError.inTheFuture) { try stances.set(.ally, on: rent, for: [ada], day: "2027-01-16") }
        for day in ["2026-02-30", "yesterday", ""] {
            #expect(throws: StanceError.invalidDate) { try stances.set(.ally, on: rent, for: [ada], day: day) }
        }
        #expect(throws: StanceError.wrongKind) { try stances.set(.ally, on: rent, for: [ada, transit]) }
        #expect(throws: StanceError.wrongKind) { try stances.set(.ally, on: org, for: [ada]) }
        #expect(throws: StanceError.gone) { try stances.set(.ally, on: "gone", for: [ada]) }
        #expect(try test.count("stance") == 0)
        // Someone who's gone is left out.
        #expect(try stances.set(.ally, on: rent, for: [ada, "gone"]).recordIDs == [ada])
    }

    @Test func onlyWhoChangedIsMarkedAsEdited() throws {
        try stances.set(.ally, on: rent, for: [ada])
        func edited(_ id: String) throws -> String? { try test.records.record(id: id)?.updatedAt }
        let before = (try edited(ada), try edited(ben), try edited(rent))
        test.advanceClock()
        try stances.set(.ally, on: rent, for: [ada, ben])
        #expect(try edited(ada) == before.0)
        #expect(try edited(ben)! > before.1!)
        #expect(try edited(rent) == before.2)
    }

    // MARK: Undo and deleting

    @Test func undoTakesBackOnlyWhatItAdded() throws {
        try stances.set(.neutral, on: rent, for: [ada])
        test.advanceClock()
        let change = try stances.set(.ally, on: rent, for: [ada, ben])
        test.advanceClock()
        try stances.set(.opponent, on: rent, for: [ben])
        let redo = try change.applied(to: test.database)
        #expect(try current(ada) == .neutral && current(ben) == .opponent)
        #expect(try levels(ben) == [.opponent])
        let again = try redo.applied(to: test.database)
        #expect(try current(ada) == .ally && levels(ben) == [.opponent, .ally])
        #expect(again == change)
    }

    // MARK: A new issue

    private func issues() throws -> [String] { try stances.issues().map(\.name) }

    @Test func aNewIssueIsMadeWithTheStance() throws {
        let change = try stances.set(.ally, on: .new(name: "  Library Hours\n "), for: [ada, org], note: "Asked for Sundays")
        let made = try #require(stances.issues().first { $0.name == "Library Hours" })
        #expect(made.kind == .issue && change.issueIDs == [made.id] && change.recordIDs == [ada, org])
        #expect(try stances.current(on: made.id) == [ada: .ally, org: .ally])
        #expect(try stances.history(of: ada).map(\.note) == ["Asked for Sundays"])
        // It can be found like any other.
        #expect(try test.records.rows(RecordQuery(kind: .issue, searchText: "library")).map(\.id) == [made.id])
    }

    @Test func undoTakesBackBoth() throws {
        let undo = try stances.set(.ally, on: .new(name: "Library Hours"), for: [ada])
        let id = try #require(undo.issueIDs.first)
        let redo = try undo.applied(to: test.database)
        #expect(try issues() == ["Rent", "Transit"] && stances.history(of: ada).isEmpty)
        let again = try redo.applied(to: test.database)
        #expect(try issues() == ["Library Hours", "Rent", "Transit"] && stances.current(on: id) == [ada: .ally])
        _ = try again.applied(to: test.database)
        #expect(try issues() == ["Rent", "Transit"])
    }

    @Test func aNameThatsTakenUsesThatIssue() throws {
        let change = try stances.set(.ally, on: .new(name: " RENT "), for: [ada])
        #expect(change.issueIDs == [rent])
        #expect(try issues() == ["Rent", "Transit"] && current(ada) == .ally)
        // Undoing it leaves the issue that was there before.
        _ = try change.applied(to: test.database)
        #expect(try issues() == ["Rent", "Transit"] && current(ada) == nil)
    }

    @Test func aNewIssueCanBeRefused() throws {
        #expect(throws: StanceError.emptyName) { try stances.set(.ally, on: .new(name: " \n "), for: [ada]) }
        // It would be a second one with that name, or a stance nobody sees.
        try test.records.archive([rent])
        #expect(throws: StanceError.inTheArchive) { try stances.set(.ally, on: .new(name: "rent"), for: [ada]) }
        // A place can't have a stance, and then there's no issue either.
        let hall = try test.records.create(.place, name: "Hall").id
        #expect(throws: StanceError.wrongKind) { try stances.set(.ally, on: .new(name: "Library Hours"), for: [ada, hall]) }
        #expect(throws: StanceError.inTheFuture) { try stances.set(.ally, on: .new(name: "Library Hours"), for: [ada], day: "2027-02-01") }
        #expect(try issues() == ["Rent", "Transit"])
    }

    @Test func oneCanBeDeletedFromTheHistory() throws {
        try stances.set(.neutral, on: rent, for: [ada])
        test.advanceClock()
        try stances.set(.activeOpponent, on: rent, for: [ada], note: "Wrong Ada")
        let slip = try stances.history(of: ada)[0]
        let change = try stances.delete(slip.id)
        #expect(try current(ada) == .neutral && levels(ada) == [.neutral])
        _ = try change.applied(to: test.database)
        #expect(try stances.history(of: ada)[0] == slip)
        // Without any, the stance is Unknown again.
        for stance in try stances.history(of: ada) { try stances.delete(stance.id) }
        #expect(try current(ada) == nil)
        #expect(try stances.delete(slip.id).isEmpty)
    }

    @Test func undoSkipsWhatIsGone() throws {
        let set = try stances.set(.ally, on: rent, for: [ada, ben])
        let undone = try set.applied(to: test.database)
        try test.records.archive([ada])
        try test.records.deleteForever([ada])
        #expect(try undone.applied(to: test.database).recordIDs == [ben])
        let deletion = try stances.delete(try stances.history(of: ben)[0].id)
        try test.records.archive([rent])
        try test.records.deleteForever([rent])
        #expect(try deletion.applied(to: test.database).isEmpty)
        #expect(try test.count("stance") == 0)
    }

    @Test func anIssueDeletedForeverTakesItsStancesAlong() throws {
        try stances.set(.ally, on: rent, for: [ada])
        try stances.set(.opponent, on: transit, for: [ada])
        try test.records.archive([rent])
        #expect(try stances.history(of: ada).contains { $0.issue.id == rent && $0.issue.isArchived })
        try test.records.deleteForever([rent])
        #expect(try levels(ada) == [.opponent])
        #expect(try stances.issues().map(\.name) == ["Transit"])
    }

    // MARK: Lists

    private func names(_ filters: [StanceFilter] = [], sort: RecordSort = RecordSort()) throws -> [String] {
        try test.records.rows(RecordQuery(kind: .person, stanceFilters: filters, sort: sort)).map(\.name)
    }

    @Test func listsFilterByStance() throws {
        _ = try test.records.create(.person, name: "Cleo")
        try stances.set(.activeAlly, on: rent, for: [ada])
        try stances.set(.opponent, on: rent, for: [ben])
        try stances.set(.ally, on: transit, for: [ada, ben])
        #expect(try names([StanceFilter(issueID: rent, levels: [.ally, .activeAlly])]) == ["Ada"])
        #expect(try names([StanceFilter(issueID: rent, levels: [.opponent, .activeAlly])]) == ["Ada", "Ben"])
        #expect(try names([StanceFilter(issueID: rent, levels: [], includesUnknown: true)]) == ["Cleo"])
        #expect(try names([StanceFilter(issueID: rent, levels: [.opponent], includesUnknown: true)]) == ["Ben", "Cleo"])
        #expect(try names([StanceFilter(issueID: rent, levels: [])]) == [])
        // They add up.
        #expect(try names([StanceFilter(issueID: rent, levels: [.opponent]), StanceFilter(issueID: transit, levels: [.ally])]) == ["Ben"])
        // It's about where they are now.
        test.advanceClock()
        try stances.set(.neutral, on: rent, for: [ada])
        #expect(try names([StanceFilter(issueID: rent, levels: [.activeAlly])]) == [])
    }

    @Test func listsSortByStanceWithUnknownLast() throws {
        let cleo = try test.records.create(.person, name: "Cleo").id
        _ = try test.records.create(.person, name: "Dov")
        try stances.set(.activeAlly, on: rent, for: [ada])
        try stances.set(.opponent, on: rent, for: [ben])
        try stances.set(.activeAlly, on: rent, for: [cleo])
        #expect(try names(sort: RecordSort(column: .stance(rent))) == ["Ben", "Ada", "Cleo", "Dov"])
        #expect(try names(sort: RecordSort(column: .stance(rent), ascending: false)) == ["Ada", "Cleo", "Ben", "Dov"])
        #expect(try names(sort: RecordSort(column: .stance("gone"), ascending: false)) == ["Ada", "Ben", "Cleo", "Dov"])
    }

    @Test func listsAndColumnsHearAboutStances() async throws {
        var rows = test.records.observeRows(RecordQuery(stanceFilters: [StanceFilter(issueID: rent, levels: [.ally])])).makeAsyncIterator()
        var columns = stances.observeCurrent(on: [rent, transit]).makeAsyncIterator()
        var history = stances.observeHistory(of: ada).makeAsyncIterator()
        #expect(try await rows.next()?.count == 0)
        #expect(try await columns.next() == [rent: [:], transit: [:]])
        #expect(try await history.next() == [])
        try stances.set(.ally, on: rent, for: [ada])
        #expect(try await rows.next()?.map(\.name) == ["Ada"])
        #expect(try await columns.next() == [rent: [ada: .ally], transit: [:]])
        #expect(try await history.next()?.map(\.level) == [.ally])
    }

    @Test func issuesAreInNameOrder() async throws {
        let bikes = try test.records.create(.issue, name: "bike lanes").id
        #expect(try stances.issues().map(\.name) == ["bike lanes", "Rent", "Transit"])
        var issues = stances.observeIssues().makeAsyncIterator()
        _ = try await issues.next()
        try test.records.archive([bikes])
        #expect(try await issues.next()?.first?.isArchived == true)
    }

    // MARK: The Spectrum

    /// Names by where they stand, in the list's order. Nil is Unknown.
    private func spectrum(kind: RecordKind? = nil, tag: String? = nil, search: String = "") throws -> [StanceLevel?: [String]] {
        Dictionary(grouping: try test.records.rows(query(kind: kind, tag: tag, search: search)), by: \.stance).mapValues { $0.map(\.name) }
    }

    private func query(kind: RecordKind? = nil, tag: String? = nil, search: String = "") -> RecordQuery {
        RecordQuery(kind: kind, searchText: search, tagID: tag, smartList: .spectrum(issueID: rent, today: today))
    }

    private func link(_ from: String, _ type: BuiltInLinkType, _ to: String, _ details: LinkDetails = LinkDetails()) throws {
        try test.links.link([from], to: .record(to), as: LinkLabel(typeID: type.id, isForward: true, text: ""), details)
    }

    @Test func everyoneIsInTheirColumn() throws {
        try stances.set(.ally, on: rent, for: [ada, org])
        try stances.set(.activeOpponent, on: rent, for: [ben])
        try stances.set(.ally, on: transit, for: [ben])
        #expect(try spectrum() == [.ally: ["Ada", "Example Org"], .activeOpponent: ["Ben"]])
        #expect(try spectrum(kind: .org) == [.ally: ["Example Org"]])
        try test.tags.add(["tenant"], to: [ben])
        let tag = try #require(try test.strings("SELECT id FROM tag").first)
        #expect(try spectrum(tag: tag) == [.activeOpponent: ["Ben"]])
        #expect(try spectrum(kind: .org, tag: tag) == [:])
        #expect(try spectrum(search: "exam") == [.ally: ["Example Org"]])
        try test.records.archive([ben])
        #expect(try spectrum() == [.ally: ["Ada", "Example Org"]])
        // Nothing else fills it in.
        #expect(try test.records.rows(RecordQuery()).allSatisfy { $0.stance == nil })
    }

    @Test func unknownIsWhoeverIsLinkedWithoutAStance() throws {
        let campaign = try test.records.create(.campaign, name: "Campaign").id, event = try test.records.create(.event, name: "Event").id
        let direct = try test.records.create(.person, name: "Direct").id, past = try test.records.create(.person, name: "Past").id
        try link(campaign, .about, rent)
        try link(event, .about, rent)
        #expect(try spectrum() == [:])
        try link(ada, .attended, event)
        try link(org, .involvedIn, campaign)
        // The other way round: the campaign targets them.
        try link(campaign, .targets, ben)
        try link(rent, .relatedTo, direct)
        try link(past, .relatedTo, rent, LinkDetails(endedOn: "2020-01-01"))
        // Both ways in, and once in the tray.
        try link(ada, .relatedTo, rent)
        #expect(try spectrum() == [nil: ["Ada", "Ben", "Direct", "Example Org"]])
        #expect(try spectrum(kind: .org) == [nil: ["Example Org"]])
        try stances.set(.neutral, on: rent, for: [ada])
        #expect(try spectrum() == [.neutral: ["Ada"], nil: ["Ben", "Direct", "Example Org"]])
        try test.records.archive([ben])
        #expect(try spectrum() == [.neutral: ["Ada"], nil: ["Direct", "Example Org"]])
    }

    @Test func linksToOtherThingsDoNotCount() throws {
        let campaign = try test.records.create(.campaign, name: "Campaign").id, other = try test.records.create(.campaign, name: "Other").id
        // This campaign was about it once, and the other is only related to it.
        try link(campaign, .about, rent, LinkDetails(isCurrent: false))
        try link(other, .relatedTo, rent)
        try link(ada, .involvedIn, campaign)
        try link(ben, .involvedIn, other)
        try link(ada, .knows, ben)
        #expect(try spectrum() == [:])
    }

    /// Two people with one name need something to tell them apart. Nobody else does.
    @Test func sameNamesGetASecondLine() throws {
        let other = try test.records.create(.person, name: "ada").id, third = try test.records.create(.person, name: "Ada").id
        let fourth = try test.records.create(.org, name: "Ada").id
        _ = try test.records.setText("ada@example.org", of: .email, for: [ada])
        _ = try test.records.setText("ben@example.org", of: .email, for: [ben])
        _ = try test.records.setText("Tenants union", of: .category, for: [fourth])
        try test.tags.add(["tenant", "Renter"], to: [other])
        let rows = try test.records.rows(RecordQuery())
        #expect(rows.secondLines == [ada: "ada@example.org", other: "Renter, tenant", fourth: "Tenants union"])
        #expect(rows.contains { $0.id == third })
        #expect(rows.filter { $0.kind == .issue }.secondLines == [:])
    }

    @Test func theSpectrumHearsAboutEverything() async throws {
        var seen = test.records.observeRows(query()).makeAsyncIterator()
        #expect(try await seen.next() == [])
        try link(ada, .relatedTo, rent)
        var rows = try #require(try await seen.next())
        #expect(rows.map(\.name) == ["Ada"] && rows[0].stance == nil)
        try stances.set(.ally, on: rent, for: [ada])
        rows = try #require(try await seen.next())
        #expect(rows.map(\.name) == ["Ada"] && rows[0].stance == .ally)
        _ = try test.records.setText("Ada B", of: .name, for: [ada])
        #expect(try await seen.next()?.map(\.name) == ["Ada B"])
    }

    /// The issue's own counts come from the same list, so they can't say something else.
    @Test func theCountsKeepUp() async throws {
        var seen = test.records.observeStanceCounts(on: rent, today: today).makeAsyncIterator()
        #expect(try await seen.next() == [:])
        try link(ada, .relatedTo, rent)
        #expect(try await seen.next() == [nil: 1])
        try stances.set(.ally, on: rent, for: [ada, ben, org])
        #expect(try await seen.next() == [.ally: 3])
        try test.records.archive([ben])
        #expect(try await seen.next() == [.ally: 2])
    }

    @Test func everyReaderAgrees() throws {
        try SampleData.generate(count: 300, into: test.database)
        try SampleData.addStances(to: test.database)
        let issue = try #require(try stances.issues().first { $0.name.hasPrefix("Sample") }).id
        let current = try stances.current(on: issue)
        #expect(current.count > 30 && Set(current.values) == Set(StanceLevel.allCases))
        let found = try test.records.rows(RecordQuery(smartList: .spectrum(issueID: issue, today: Timestamp.day(from: .now))))
        #expect(Dictionary(uniqueKeysWithValues: found.compactMap { row in row.stance.map { (row.id, $0) } }) == current)
        for level in StanceLevel.allCases {
            let rows = try test.records.rows(RecordQuery(stanceFilters: [StanceFilter(issueID: issue, levels: [level])]))
            #expect(Set(rows.map(\.id)) == Set(current.filter { $0.value == level }.keys))
        }
        for id in current.keys.prefix(40) {
            let history = try stances.history(of: id)
            #expect(history.first { $0.issue.id == issue }?.level == current[id])
        }
        #expect(try stances.history(of: current.keys.first!).allSatisfy { $0.note?.hasPrefix("Sample: ") ?? true })
    }
}
