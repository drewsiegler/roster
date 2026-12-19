import Foundation
import Testing
@testable import RosterKit

struct LinkRepositoryTests {
    private let test: TestDatabase
    private var links: LinkRepository { test.links }
    /// The day on the test's clock.
    private var today: String { Timestamp.day(from: Date(timeIntervalSince1970: 1_800_000_000)) }

    init() throws { test = try TestDatabase() }

    private func make(_ kind: RecordKind, _ name: String) throws -> String { try test.records.create(kind, name: name).id }

    private func label(_ text: String, _ from: RecordKind, _ to: RecordKind) throws -> LinkLabel {
        try #require(LinkType.labels(in: links.types(), from: [from], to: to).first { $0.text == text })
    }

    /// Like "members: Sample One (chair)".
    private func shown(_ id: String) throws -> [String] {
        try links.links(of: id).map { "\($0.label.text): \($0.other.name)" + ($0.details.role.map { " (\($0))" } ?? "") }
    }

    // MARK: Linking

    @Test func twelvePeopleJoinAnOrgInOneChange() throws {
        let people = try (1...12).map { try make(.person, "Sample Person \($0)") }
        let org = try make(.org, "Sample Org")
        let change = try links.link(people, to: .record(org), as: label("member of", .person, .org))
        // In the order a person would put them, with 2 before 10.
        #expect(try shown(org) == (1...12).map { "members: Sample Person \($0)" })
        for id in people { #expect(try shown(id) == ["member of: Sample Org"]) }
        #expect(change.recordIDs == Set(people + [org]))
        _ = try change.applied(to: test.database)
        #expect(try test.count("link") == 0)
    }

    /// Several orgs can be given one person, reading the same link from its other end.
    @Test func linkingFromTheOtherEndIsTheSameLink() throws {
        let person = try make(.person, "Sample Person")
        let orgs = try ["Sample A", "Sample B"].map { try make(.org, $0) }
        try links.link(orgs, to: .record(person), as: label("members", .org, .person))
        #expect(try shown(person) == ["member of: Sample A", "member of: Sample B"])
        #expect(try links.alreadyLinked([person], to: orgs[0], as: label("member of", .person, .org)) == 1)
    }

    @Test func aSymmetricLinkShowsOnBothRecords() throws {
        let (one, two) = (try make(.person, "Sample One"), try make(.person, "Sample Two"))
        let knows = try label("knows", .person, .person)
        try links.link([one], to: .record(two), as: knows)
        #expect(try shown(one) == ["knows: Sample Two"])
        #expect(try shown(two) == ["knows: Sample One"])
        // The label is the same one from either side, so they group together.
        #expect(try links.links(of: one).map(\.label) + links.links(of: two).map(\.label) == [knows, knows])
    }

    @Test(arguments: [false, true]) func linkingAgainChangesNothing(fromTheOtherSide: Bool) throws {
        let (one, two) = (try make(.person, "Sample One"), try make(.person, "Sample Two"))
        let knows = try label("knows", .person, .person)
        try links.link([one], to: .record(two), as: knows, LinkDetails(role: "neighbor"))
        let (from, to) = fromTheOtherSide ? (two, one) : (one, two)
        #expect(try links.alreadyLinked([from], to: to, as: knows) == 1)
        #expect(try links.link([from], to: .record(to), as: knows).isEmpty)
        #expect(try shown(one) == ["knows: Sample Two (neighbor)"])
    }

    @Test func onlyTheNewOnesAreLinked() throws {
        let people = try (1...3).map { try make(.person, "Sample \($0)") }
        let org = try make(.org, "Sample Org")
        let member = try label("member of", .person, .org)
        try links.link([people[1]], to: .record(org), as: member, LinkDetails(role: "chair"))
        #expect(try links.alreadyLinked(people, to: org, as: member) == 1)
        let change = try links.link(people, to: .record(org), as: member, LinkDetails(role: "volunteer"))
        #expect(try shown(org) == ["members: Sample 1 (volunteer)", "members: Sample 2 (chair)", "members: Sample 3 (volunteer)"])
        _ = try change.applied(to: test.database)
        #expect(try shown(org) == ["members: Sample 2 (chair)"])
        // Another kind of link between the same two is fine.
        try links.link([people[1]], to: .record(org), as: label("leads", .person, .org))
        #expect(try shown(people[1]) == ["member of: Sample Org (chair)", "leads: Sample Org"])
    }

    @Test func someoneWhoLeftCanRejoin() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        let member = try label("member of", .person, .org)
        for details in [LinkDetails(isCurrent: false), LinkDetails(endedOn: "2020-01-01"), LinkDetails()] {
            #expect(try links.alreadyLinked([person], to: org, as: member) == 0)
            #expect(try !links.link([person], to: .record(org), as: member, details).isEmpty)
        }
        #expect(try links.alreadyLinked([person], to: org, as: member) == 1)
        // Making a past link current again would be a double.
        let past = try #require(try links.links(of: person).first { !$0.details.isCurrent })
        #expect(throws: LinkError.alreadyLinked) { try links.update(past.id, to: LinkDetails()) }
    }

    @Test func aRecordIsNeverLinkedToItself() throws {
        let orgs = try (1...3).map { try make(.org, "Sample \($0)") }
        let partner = try label("coalition partner", .org, .org)
        try links.link(orgs, to: .record(orgs[0]), as: partner)
        #expect(try shown(orgs[0]) == ["coalition partner: Sample 2", "coalition partner: Sample 3"])
        #expect(try links.link([orgs[0]], to: .record(orgs[0]), as: partner).isEmpty)
    }

    @Test func aLabelThatDoesNotFitIsRefused() throws {
        let (person, place) = (try make(.person, "Sample"), try make(.place, "Sample Place"))
        let member = try label("member of", .person, .org)
        #expect(throws: LinkError.labelDoesNotFit) { try links.link([person], to: .record(place), as: member) }
        #expect(throws: LinkError.labelDoesNotFit) { try links.link([person], to: .new(.place, name: "New Place"), as: member) }
        #expect(try test.count("link") == 0 && test.count("record") == 2)
    }

    @Test func linkingToANewRecordIsAllOrNothing() throws {
        let person = try make(.person, "Sample")
        let member = try label("member of", .person, .org)
        #expect(throws: LinkError.emptyName) { try links.link([person], to: .new(.org, name: " \n "), as: member) }
        #expect(throws: LinkError.invalidDate) { try links.link([person], to: .new(.org, name: "New Org"), as: member, LinkDetails(startedOn: "soon")) }
        // Nobody is left to link, so there's no reason for the new record.
        #expect(try links.link(["gone"], to: .new(.org, name: "New Org"), as: member).isEmpty)
        #expect(try test.count("record") == 1)
        let change = try links.link([person], to: .new(.org, name: " New  Org\n"), as: member)
        #expect(try test.strings("SELECT name FROM record WHERE kind = 'org'") == ["New  Org"])
        #expect(try shown(person) == ["member of: New  Org"])
        // Nothing is ever deleted outside the Archive, so the new record stays.
        _ = try change.applied(to: test.database)
        #expect(try test.count("record") == 2 && test.count("link") == 0)
    }

    // MARK: Dates and details

    @Test func aLinkIsPastTheDayAfterItEnds() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        try links.link([person], to: .record(org), as: label("works at", .person, .org), LinkDetails(endedOn: today))
        let link = try #require(try links.links(of: person).first)
        #expect(!link.isPast(on: today))
        #expect(link.isPast(on: "2099-01-01"))
        _ = try links.update(link.id, to: LinkDetails(isCurrent: false))
        #expect(try links.links(of: person).first?.isPast(on: "2000-01-01") == true)
    }

    @Test func datesHaveToBeInOrder() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        let works = try label("works at", .person, .org)
        #expect(throws: LinkError.endsBeforeItStarts) {
            try links.link([person], to: .record(org), as: works, LinkDetails(startedOn: "2026-02-01", endedOn: "2026-01-31"))
        }
        #expect(throws: LinkError.invalidDate) { try links.link([person], to: .record(org), as: works, LinkDetails(endedOn: "2026-02-31")) }
        try links.link([person], to: .record(org), as: works, LinkDetails(role: "  organizer\n", startedOn: "2026-01-31", endedOn: "2026-01-31", note: " Two\nlines "))
        #expect(try links.links(of: person).first?.details == LinkDetails(role: "organizer", startedOn: "2026-01-31", endedOn: "2026-01-31", note: "Two\nlines"))
    }

    @Test func linkingCountsAsAChangeToBothRecords() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        let before = try #require(try test.records.record(id: org)).updatedAt
        test.advanceClock()
        try links.link([person], to: .record(org), as: label("member of", .person, .org))
        for id in [person, org] { #expect(try #require(try test.records.record(id: id)).updatedAt > before) }
    }

    @Test func resultsSayWhoIsWho() throws {
        let org = try make(.org, "Sample Org")
        let people = try (1...3).map { _ in try make(.person, "Sample Person") }
        try test.records.setText("sample@example.org", of: .email, for: [people[0]])
        try test.tags.add(["Housing", "Arts"], to: [people[1]])
        try test.records.archive([people[2]])
        try links.link(people, to: .record(org), as: label("member of", .person, .org))
        let others = try links.links(of: org).map(\.other)
        #expect(Set(others.map(\.detail)) == ["sample@example.org", "Arts, Housing", nil])
        #expect(others.filter(\.isArchived).map(\.id) == [people[2]])
    }

    // MARK: Undo

    @Test(arguments: ["link", "edit", "remove"]) func undoAndRedo(of action: String) throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        let works = try label("works at", .person, .org)
        func all() throws -> [RecordLink] { try links.links(of: person) }
        if action != "link" { try links.link([person], to: .record(org), as: works, LinkDetails(role: "organizer", note: "Note")) }
        let before = try all()
        let change = switch action {
        case "link": try links.link([person], to: .record(org), as: works)
        case "edit": try links.update(before[0].id, to: LinkDetails(role: "director", startedOn: "2026-01-01", isCurrent: false))
        default: try links.remove([before[0].id])
        }
        let after = try all()
        #expect(before != after)
        let redo = try change.applied(to: test.database)
        #expect(try all() == before)
        let undo = try redo.applied(to: test.database)
        #expect(try all() == after)
        #expect(undo == change)
    }

    @Test func anEditThatChangesNothingIsEmpty() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        try links.link([person], to: .record(org), as: label("works at", .person, .org), LinkDetails(role: "organizer"))
        let link = try #require(try links.links(of: person).first)
        #expect(try links.update(link.id, to: LinkDetails(role: " organizer ")).isEmpty)
        #expect(try links.update("gone", to: LinkDetails()).isEmpty)
    }

    @Test func undoSkipsWhatIsGone() throws {
        let people = try (1...2).map { try make(.person, "Sample \($0)") }
        let org = try make(.org, "Sample Org")
        try links.link(people, to: .record(org), as: label("member of", .person, .org))
        let removal = try links.remove(try links.links(of: org).map(\.id))
        try test.records.archive([people[0]])
        try test.records.deleteForever([people[0]])
        _ = try removal.applied(to: test.database)
        #expect(try shown(org) == ["members: Sample 2"])

        let again = try links.remove(try links.links(of: org).map(\.id))
        try test.execute("DELETE FROM linkType WHERE id = ?", [BuiltInLinkType.memberOf.id])
        #expect(try again.applied(to: test.database).isEmpty)
    }

    @Test func undoNeverDoublesALink() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        let member = try label("member of", .person, .org)
        try links.link([person], to: .record(org), as: member)
        let removal = try links.remove(try links.links(of: org).map(\.id))
        try links.link([person], to: .record(org), as: member, LinkDetails(role: "chair"))
        #expect(try removal.applied(to: test.database).isEmpty)
        #expect(try shown(org) == ["members: Sample (chair)"])

        let ended = try links.update(try links.links(of: org)[0].id, to: LinkDetails(isCurrent: false))
        try links.link([person], to: .record(org), as: member)
        #expect(try ended.applied(to: test.database).isEmpty)
        #expect(try links.links(of: org).count { $0.details.isCurrent } == 1)
    }

    // MARK: Archiving and deleting

    @Test func archivingKeepsLinksAndDeletingForeverRemovesThem() throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        try links.link([person], to: .record(org), as: label("member of", .person, .org))
        try test.records.archive([org])
        #expect(try links.links(of: person).map(\.other.isArchived) == [true])
        try test.records.deleteForever([org])
        #expect(try links.links(of: person).isEmpty)
        #expect(try test.count("link") == 0)
    }

    // MARK: Watching

    @Test func watchingSeesLinksNamesAndTypes() async throws {
        let (person, org) = (try make(.person, "Sample"), try make(.org, "Sample Org"))
        var updates = links.observeLinks(of: person).makeAsyncIterator()
        #expect(try await updates.next() == [])
        try links.link([person], to: .record(org), as: label("member of", .person, .org))
        #expect(try await updates.next()?.map(\.other.name) == ["Sample Org"])
        try test.records.setText("Renamed Org", of: .name, for: [org])
        #expect(try await updates.next()?.map(\.other.name) == ["Renamed Org"])
        try test.execute("UPDATE linkType SET name = 'belongs to' WHERE id = ?", [BuiltInLinkType.memberOf.id])
        #expect(try await updates.next()?.map(\.label.text) == ["belongs to"])
    }
}
