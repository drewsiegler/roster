import Testing
@testable import RosterKit

struct LadderTests {
    private let test = try! TestDatabase()
    private var ladders: LadderRepository { LadderRepository(test.database) }

    private func names(_ kind: RecordKind, adversarial: Bool = false) throws -> [String] {
        // From the weakest, so the first is ±1.
        try test.records.engagementLevels(for: kind).filter { $0.isAdversarial == adversarial }
            .sorted { abs($0.rank) < abs($1.rank) }.map(\.name)
    }

    private func level(_ name: String, _ kind: RecordKind = .person) throws -> EngagementLevel {
        try #require(try test.records.engagementLevels(for: kind).first { $0.name == name })
    }

    /// One record on every level, and one on none. The middle ones are archived.
    private func fill(_ kind: RecordKind) throws {
        for level in try test.records.engagementLevels(for: kind) {
            let id = try test.records.create(kind, name: "On \(level.name)").id
            _ = try test.records.setEngagement(level.rank, for: [id])
            if abs(level.rank) == 3 { _ = try test.records.archive([id]) }
        }
        _ = try test.records.create(kind, name: "On nothing")
    }

    /// What everyone's level is called now, by record name.
    private func places(_ kind: RecordKind) throws -> [String: String] {
        let levels = try test.records.engagementLevels(for: kind)
        return Dictionary(uniqueKeysWithValues: try test.records.rows(RecordQuery(kind: kind, scope: .includingArchived)).map { row in
            (row.name, row.engagementRank.map { rank in levels.first { $0.rank == rank }?.name ?? "a level that isn't there" } ?? "nothing")
        })
    }

    private func expectEveryoneStayed(_ kind: RecordKind, except moved: [String: String] = [:], _ comment: Comment? = nil) throws {
        for (record, level) in try places(kind) {
            #expect(record == "On \(level)" || moved[record] == level, "\(record) is on \(level). \(comment?.rawValue ?? "")")
        }
    }

    private func ranks(_ kind: RecordKind) throws -> [Int] { try test.records.engagementLevels(for: kind).map(\.rank) }

    // MARK: Renaming

    @Test func renamingKeepsTheNumberAndTheRecords() throws {
        try fill(.person)
        try ladders.rename(level("Volunteer"), to: "  Regular\n")
        #expect(try names(.person) == ["Contact", "Supporter", "Regular", "Leader", "Core"])
        #expect(try places(.person)["On Volunteer"] == "Regular")
        // The same words again, or only different capitals, are fine.
        try ladders.rename(level("Regular"), to: "Regular")
        try ladders.rename(level("Regular"), to: "REGULAR")
        #expect(try level("REGULAR").rank == 3)
    }

    @Test(arguments: ["", "  \n", "Leader", " leader ", "Léader"]) func namesThatCannotBeUsed(name: String) throws {
        let error: LadderError = name.allSatisfy(\.isWhitespace) ? .emptyName : .nameTaken
        let volunteer = try level("Volunteer")
        #expect(throws: error) { try ladders.rename(volunteer, to: name) }
        #expect(throws: error) { try ladders.add(name, above: 3, adversarial: false, kind: .person) }
        #expect(try names(.person) == ["Contact", "Supporter", "Volunteer", "Leader", "Core"])
    }

    /// Both of an org's ladders are in one menu. People have a menu of their own.
    @Test func anOrgsLaddersCannotShareAName() throws {
        let wary = try level("Wary", .org)
        #expect(throws: LadderError.nameTaken) { try ladders.rename(wary, to: "Partner") }
        #expect(throws: LadderError.nameTaken) { try ladders.add("aware", above: nil, adversarial: true, kind: .org) }
        try ladders.rename(wary, to: "Contact")
        #expect(try names(.org, adversarial: true).first == "Contact")
    }

    // MARK: Adding

    @Test(arguments: [(Int?.none, 0), (1, 1), (3, 3), (5, 5)]) func addingMovesTheLevelsAboveUp(above: Int?, position: Int) throws {
        for (kind, adversarial) in [(RecordKind.person, false), (.org, false), (.org, true)] {
            try fill(kind)
            let before = try names(kind, adversarial: adversarial), other = try names(kind, adversarial: !adversarial)
            let sign = adversarial ? -1 : 1
            let change = try ladders.add("New one", above: above.map { $0 * sign }, adversarial: adversarial, kind: kind)
            var expected = before
            expected.insert("New one", at: position)
            #expect(try names(kind, adversarial: adversarial) == expected)
            #expect(try names(kind, adversarial: !adversarial) == other)
            try expectEveryoneStayed(kind)
            #expect(try !places(kind).values.contains("New one"))
            // What it says happened is what happened.
            #expect(change.kind == kind && change.removed == nil)
            for old in 1...5 { #expect(change.rank(after: old * sign) == (old > position ? old + 1 : old) * sign) }
            #expect(change.rank(after: nil) == nil)
            #expect(change.rank(after: -2 * sign) == -2 * sign)
            let levels = try ranks(kind).filter { ($0 < 0) == adversarial }
            #expect(levels.map(abs).sorted() == Array(1...6))
            try test.execute("DELETE FROM record")
            _ = try ladders.remove(level("New one", kind), movingTo: nil)
        }
    }

    @Test func sevenIsTheMostEachLadderHolds() throws {
        for name in ["Six", "Seven"] { _ = try ladders.add(name, above: 5, adversarial: false, kind: .org) }
        #expect(throws: LadderError.full) { try ladders.add("Eight", above: 5, adversarial: false, kind: .org) }
        #expect(try names(.org).count == 7)
        // The other one still has room.
        _ = try ladders.add("Minus six", above: -5, adversarial: true, kind: .org)
        #expect(try names(.org, adversarial: true).last == "Minus six")
    }

    @Test func thingsThatAreNotThere() throws {
        #expect(throws: LadderError.gone) { try ladders.add("New one", above: 9, adversarial: false, kind: .person) }
        // Only orgs have an adversarial ladder, and only people and orgs have any.
        #expect(throws: LadderError.gone) { try ladders.add("New one", above: nil, adversarial: true, kind: .person) }
        #expect(throws: LadderError.gone) { try ladders.add("New one", above: nil, adversarial: false, kind: .event) }
        #expect(throws: LadderError.gone) { try ladders.add("New one", above: 2, adversarial: true, kind: .org) }
        // Settings can be a moment behind.
        let old = try level("Volunteer")
        _ = try ladders.add("New one", above: nil, adversarial: false, kind: .person)
        #expect(throws: LadderError.gone) { try ladders.rename(old, to: "Regular") }
        #expect(throws: LadderError.gone) { try ladders.remove(old, movingTo: nil) }
        #expect(throws: LadderError.gone) { try ladders.countUsing(old) }
        #expect(try names(.person) == ["New one", "Contact", "Supporter", "Volunteer", "Leader", "Core"])
    }

    // MARK: Removing

    @Test(arguments: [1, 3, 5]) func removingClosesTheGap(rank: Int) throws {
        for (kind, adversarial) in [(RecordKind.person, false), (.org, false), (.org, true)] {
            try fill(kind)
            let sign = adversarial ? -1 : 1
            let before = try names(kind, adversarial: adversarial), other = try names(kind, adversarial: !adversarial)
            let removed = try level(before[rank - 1], kind)
            // The next one down, or for the first one, no level.
            let target = rank == 1 ? nil : (rank - 1) * sign
            let change = try ladders.remove(removed, movingTo: target)
            #expect(try names(kind, adversarial: adversarial) == before.filter { $0 != removed.name })
            #expect(try names(kind, adversarial: !adversarial) == other)
            let destination = rank == 1 ? "nothing" : before[rank - 2]
            #expect(try places(kind)["On \(removed.name)"] == destination)
            try expectEveryoneStayed(kind, except: ["On \(removed.name)": destination])
            #expect(change.removed == removed.rank && change.rank(after: removed.rank) == target)
            let levels = try ranks(kind).filter { ($0 < 0) == adversarial }
            #expect(levels.map(abs).sorted() == Array(1...4))
            try test.execute("DELETE FROM record")
        }
    }

    /// The number of the level they go to can change too.
    @Test func recordsCanMoveUpWhenTheirLevelGoes() throws {
        try fill(.person)
        let change = try ladders.remove(level("Supporter"), movingTo: 5)
        #expect(try places(.person)["On Supporter"] == "Core")
        try expectEveryoneStayed(.person, except: ["On Supporter": "Core"])
        #expect(change.rank(after: 2) == 4 && change.rank(after: 5) == 4 && change.rank(after: 1) == 1)
    }

    @Test func recordsCannotMoveToALevelThatIsNotThere() throws {
        try fill(.org)
        let partner = try level("Partner", .org)
        // Itself, one that doesn't exist, and one on the other ladder.
        for target in [3, 6, 0, -1] {
            #expect(throws: LadderError.gone) { try ladders.remove(partner, movingTo: target) }
        }
        #expect(try names(.org).count == 5)
        try expectEveryoneStayed(.org)
    }

    @Test func onlyTheAdversarialLadderCanBeEmptied() throws {
        for kind in [RecordKind.person, .org] {
            while try names(kind).count > 1 { _ = try ladders.remove(level(names(kind)[0], kind), movingTo: nil) }
            let last = try level(names(kind)[0], kind)
            #expect(throws: LadderError.lastLevel) { try ladders.remove(last, movingTo: nil) }
        }
        while let first = try names(.org, adversarial: true).first { _ = try ladders.remove(level(first, .org), movingTo: nil) }
        #expect(try ranks(.org) == [1])
        _ = try ladders.add("Wary", above: nil, adversarial: true, kind: .org)
        #expect(try ranks(.org) == [-1, 1])
    }

    // MARK: Both

    /// Otherwise everyone would show up in Recently Touched.
    @Test func recordsDoNotCountAsChanged() throws {
        try fill(.person)
        let before = try test.strings("SELECT updatedAt FROM record ORDER BY id")
        test.advanceClock()
        _ = try ladders.add("New one", above: 1, adversarial: false, kind: .person)
        _ = try ladders.remove(level("Core"), movingTo: 5)
        #expect(try test.strings("SELECT updatedAt FROM record ORDER BY id") == before)
    }

    @Test func aFailureHalfwayChangesNothing() throws {
        try fill(.person)
        try test.execute("CREATE TRIGGER refuse BEFORE INSERT ON engagementLevel WHEN new.name = 'Core' BEGIN SELECT RAISE(ABORT, 'no'); END")
        #expect(throws: (any Error).self) { try ladders.add("New one", above: 1, adversarial: false, kind: .person) }
        #expect(throws: (any Error).self) { try ladders.remove(level("Supporter"), movingTo: 1) }
        #expect(try names(.person) == ["Contact", "Supporter", "Volunteer", "Leader", "Core"])
        try expectEveryoneStayed(.person)
    }

    @Test func countsIncludeTheArchive() async throws {
        try fill(.person)
        #expect(try ladders.countUsing(level("Volunteer")) == 1)
        #expect(try ladders.countUsing(level("Partner", .org)) == 0)
        var uses = ladders.observeLevels().makeAsyncIterator()
        var latest = try #require(try await uses.next())
        #expect(latest.filter { $0.level.kind == .person }.map(\.count) == [1, 1, 1, 1, 1])
        #expect(latest.filter { $0.level.kind == .org }.map(\.level.rank) == [-5, -4, -3, -2, -1, 1, 2, 3, 4, 5])
        _ = try ladders.remove(level("Leader"), movingTo: 3)
        while latest.count != 14 { latest = try #require(try await uses.next()) }
        #expect(latest.filter { $0.level.kind == .person }.map(\.count) == [1, 1, 2, 1])
    }

    // MARK: The filter

    @Test func theFilterFindsALevelAndStronger() throws {
        try fill(.org)
        func names(_ filter: EngagementFilter) throws -> Set<String> {
            Set(try test.records.rows(RecordQuery(kind: .org, scope: .includingArchived, engagement: filter)).map(\.name))
        }
        #expect(try names(.opposedAtLeast(-3)) == ["On Adversary", "On Opposing coalition", "On Lead adversary"])
        #expect(try names(.opposedAtLeast(-5)) == ["On Lead adversary"])
        #expect(try names(.atLeast(4)) == ["On Coalition member", "On Core partner"])
        #expect(try names(.atLeast(1)).count == 5)
    }

    @Test func filtersFollowTheirLevel() throws {
        let added = try ladders.add("New one", above: -1, adversarial: true, kind: .org)
        #expect(added.filter(after: .opposedAtLeast(-3)) == .opposedAtLeast(-4))
        #expect(added.filter(after: .opposedAtLeast(-1)) == .opposedAtLeast(-1))
        #expect(added.filter(after: .atLeast(3)) == .atLeast(3))
        let removed = try ladders.remove(level("New one", .org), movingTo: -1)
        // Its records moved, but nobody asked for a list of where they went.
        #expect(removed.filter(after: .opposedAtLeast(-2)) == nil)
        #expect(removed.filter(after: .opposedAtLeast(-4)) == .opposedAtLeast(-3))
    }
}
