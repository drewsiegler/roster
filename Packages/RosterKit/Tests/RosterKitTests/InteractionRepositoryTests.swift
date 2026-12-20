import Foundation
import Testing
@testable import RosterKit

struct InteractionRepositoryTests {
    private let test: TestDatabase
    private var log: InteractionRepository { test.interactions }
    private static let noon = "2027-01-14T20:00:00.000Z"

    init() throws { test = try TestDatabase() }

    private func make(_ kind: RecordKind, _ name: String) throws -> String { try test.records.create(kind, name: name).id }

    private func draft(_ summary: String = "Sample chat", with ids: [String], at: String = noon, _ type: InteractionType = .oneOnOne) -> LogDraft {
        LogDraft(details: InteractionDetails(type: type, occurredAt: at, summary: summary), participants: ids.map { .record($0) })
    }

    private func summaries(_ id: String) throws -> [String] { try log.interactions(of: id).map(\.details.summary) }

    private func followUp(_ id: String) throws -> [String?] {
        let row = try #require(try test.database.pool.read { try RecordRepository.followUps(of: [id], $0)[id] })
        return [row.on, row.note]
    }

    // MARK: Logging

    @Test func aMeetingShowsOnEveryoneWhoWasThere() throws {
        let people = try ["Sample B", "Sample A", "Sample C"].map { try make(.person, $0) }
        let org = try make(.org, "Sample Org")
        let change = try log.save(draft("Planning", with: people + [org], .meeting))
        for id in people + [org] { #expect(try summaries(id) == ["Planning"]) }
        let entry = try #require(log.interactions(of: org).first)
        #expect(entry.details == InteractionDetails(type: .meeting, occurredAt: Self.noon, summary: "Planning"))
        #expect(entry.participants.map(\.name) == ["Sample A", "Sample B", "Sample C", "Sample Org"])
        #expect(change.recordIDs == Set(people + [org]))
    }

    @Test func theNewestComesFirst() throws {
        let person = try make(.person, "Sample")
        for (summary, at) in [("Second", "2027-01-02T00:00:00.000Z"), ("Third", "2027-01-03T00:00:00.000Z"), ("First", "2027-01-01T00:00:00.000Z")] {
            _ = try log.save(draft(summary, with: [person], at: at))
        }
        #expect(try summaries(person) == ["Third", "Second", "First"])
    }

    /// The other things about an entry are enough when Drew is in a hurry.
    @Test(arguments: [(InteractionType.oneOnOne, "1:1"), (.canvass, "Canvass")]) func aBlankSummaryBecomesTheType(type: InteractionType, title: String) throws {
        let person = try make(.person, "Sample")
        _ = try log.save(draft(" \n ", with: [person], type))
        #expect(try summaries(person) == [title])
    }

    @Test func aSummaryIsOneLineAndNotesKeepTheirs() throws {
        let person = try make(.person, "Sample")
        var draft = draft(" Two \n lines ", with: [person])
        draft.details.body = "One\n\nTwo\n"
        _ = try log.save(draft)
        #expect(try log.interactions(of: person).map { [$0.details.summary, $0.details.body] } == [["Two lines", "One\n\nTwo"]])
    }

    /// It's midnight in California, where it's still today until 8:00 UTC tomorrow.
    @Test func nothingIsLoggedAfterToday() throws {
        let person = try make(.person, "Sample")
        _ = try log.save(draft("Tonight", with: [person], at: "2027-01-16T07:59:00.000Z"))
        #expect(throws: LogError.inTheFuture) { try log.save(draft("Tomorrow", with: [person], at: "2027-01-16T08:00:00.000Z")) }
        #expect(throws: LogError.invalidDate) { try log.save(draft("Someday", with: [person], at: "someday")) }
        #expect(try summaries(person) == ["Tonight"])
    }

    @Test func someoneHasToHaveBeenThere() throws {
        #expect(throws: LogError.noParticipants) { try log.save(draft(with: [])) }
        #expect(throws: LogError.noParticipants) { try log.save(draft(with: ["gone"])) }
        #expect(try test.count("interaction") == 0)
    }

    @Test func theSamePersonTwiceIsThereOnce() throws {
        let person = try make(.person, "Sample")
        _ = try log.save(draft(with: [person, person, "gone"]))
        #expect(try log.interactions(of: person).first?.participants.map(\.id) == [person])
    }

    @Test func someoneNewIsMadeWithTheEntry() throws {
        var new = draft(with: [])
        new.participants = [.new(.person, name: " Sample Newcomer "), .new(.org, name: "Sample Org")]
        _ = try log.save(new)
        let made = try test.records.rows(RecordQuery())
        #expect(made.map(\.name) == ["Sample Newcomer", "Sample Org"])
        #expect(try made.map { try summaries($0.id) } == [["Sample chat"], ["Sample chat"]])
    }

    @Test func nobodyIsMadeWhenSavingFails() throws {
        var new = draft(with: [])
        new.participants = [.new(.person, name: "Sample Newcomer"), .new(.org, name: " ")]
        #expect(throws: LogError.emptyName) { try log.save(new) }
        new.participants = [.new(.person, name: "Sample Newcomer")]
        new.followUp = FollowUp(on: "tomorrow")
        new.followUpFor = Set(new.participants)
        #expect(throws: RecordError.invalidValue) { try log.save(new) }
        #expect(try test.count("record") == 0)
    }

    @Test func loggingIsNotAnEdit() throws {
        let person = try test.records.create(.person, name: "Sample")
        test.advanceClock()
        _ = try log.save(draft(with: [person.id]))
        #expect(try test.records.record(id: person.id)?.updatedAt == person.updatedAt)
    }

    // MARK: Follow-ups and attendees

    @Test func aFollowUpGoesOnlyToWhoItIsFor() throws {
        let (one, two) = (try make(.person, "Sample One"), try make(.person, "Sample Two"))
        var draft = draft(with: [one, two])
        draft.participants.append(.new(.person, name: "Sample Newcomer"))
        draft.followUp = FollowUp(on: "2027-01-20", note: " Bring a flyer ")
        draft.followUpFor = [.record(two), .new(.person, name: "Sample Newcomer"), .record("someone who wasn't there")]
        let change = try log.save(draft)
        #expect(try followUp(one) == [nil, nil])
        #expect(try followUp(two) == ["2027-01-20", "Bring a flyer"])
        #expect(try test.strings("SELECT followUpOn FROM record WHERE name = 'Sample Newcomer'") == ["2027-01-20"])
        _ = try change.applied(to: test.database)
        #expect(try followUp(two) == [nil, nil])
    }

    @Test func undoPutsTheOldFollowUpBackUnlessItChanged() throws {
        let people = try ["One", "Two"].map { try make(.person, "Sample \($0)") }
        _ = try test.records.setFollowUp(FollowUp(on: "2027-01-10", note: "Old"), for: people)
        var draft = draft(with: people)
        draft.followUp = FollowUp(on: "2027-02-01")
        draft.followUpFor = Set(draft.participants)
        let undo = try log.save(draft)
        #expect(try followUp(people[0]) == ["2027-02-01", nil])
        _ = try test.records.setFollowUp(FollowUp(on: "2027-03-01", note: "Newer"), for: [people[1]])
        let redo = try undo.applied(to: test.database)
        #expect(try followUp(people[0]) == ["2027-01-10", "Old"])
        #expect(try followUp(people[1]) == ["2027-03-01", "Newer"])
        #expect(try test.count("interaction") == 0)
        _ = try redo.applied(to: test.database)
        #expect(try followUp(people[0]) == ["2027-02-01", nil])
        #expect(try followUp(people[1]) == ["2027-03-01", "Newer"])
        #expect(try test.count("interaction") == 1)
    }

    @Test func peopleBecomeAttendees() throws {
        let people = try ["One", "Two"].map { try make(.person, "Sample \($0)") }
        let (org, event) = (try make(.org, "Sample Org"), try make(.event, "Sample Rally"))
        let attended = try #require(LinkType.labels(in: test.links.types(), from: [.person], to: .event).first { $0.typeID == BuiltInLinkType.attended.id })
        _ = try test.links.link([people[0]], to: .record(event), as: attended, LinkDetails(role: "marshal"))
        var draft = draft(with: people + [org, event], .event)
        _ = try log.save(draft)
        #expect(try test.links.links(of: event).map(\.other.name) == ["Sample One"])
        draft.addsAttendees = true
        let change = try log.save(draft)
        // The one who was linked already stays as they are, and the org didn't attend.
        #expect(try test.links.links(of: event).map { [$0.label.text, $0.other.name, $0.details.role] } == [
            ["attendees", "Sample One", "marshal"], ["attendees", "Sample Two", nil],
        ])
        _ = try change.applied(to: test.database)
        #expect(try test.links.links(of: event).map(\.other.name) == ["Sample One"])
    }

    // MARK: Editing and deleting

    @Test func editingChangesWhatAndWho() throws {
        let people = try ["One", "Two", "Three"].map { try make(.person, "Sample \($0)") }
        _ = try log.save(draft("Before", with: [people[0], people[1]]))
        let old = try #require(log.interactions(of: people[0]).first)
        var edited = draft("After", with: [people[1], people[2]], at: "2027-01-01T00:00:00.000Z", .call)
        edited.editing = old.id
        let added = try test.strings("SELECT createdAt FROM interaction")
        test.advanceClock()
        let undo = try log.save(edited)
        #expect(try test.strings("SELECT createdAt FROM interaction") == added)
        #expect(try people.map(summaries) == [[], ["After"], ["After"]])
        #expect(try log.interactions(of: people[1]).map(\.id) == [old.id])
        #expect(undo.recordIDs == Set(people))
        let redo = try undo.applied(to: test.database)
        #expect(try log.interactions(of: people[0]) == [old])
        #expect(try people.map(summaries) == [["Before"], ["Before"], []])
        _ = try redo.applied(to: test.database)
        #expect(try people.map(summaries) == [[], ["After"], ["After"]])
    }

    @Test func changingNothingIsNothingToUndo() throws {
        let person = try make(.person, "Sample")
        _ = try log.save(draft(with: [person]))
        var same = draft(with: [person])
        same.editing = try log.interactions(of: person).first?.id
        test.advanceClock()
        #expect(try log.save(same).isEmpty)
    }

    @Test func anEntryThatIsGoneCannotBeEdited() throws {
        var edited = draft(with: [try make(.person, "Sample")])
        edited.editing = "gone"
        #expect(throws: LogError.gone) { try log.save(edited) }
        #expect(try log.delete("gone").isEmpty)
    }

    @Test func deletingTakesItFromEveryoneAndUndoPutsItBack() throws {
        let people = try ["One", "Two"].map { try make(.person, "Sample \($0)") }
        _ = try log.save(draft(with: people))
        let entry = try #require(log.interactions(of: people[0]).first)
        let undo = try log.delete(entry.id)
        #expect(try people.map(summaries) == [[], []])
        #expect(try test.count("interactionParticipant") == 0)
        let redo = try undo.applied(to: test.database)
        #expect(try people.map { try log.interactions(of: $0) } == [[entry], [entry]])
        _ = try redo.applied(to: test.database)
        #expect(try people.map(summaries) == [[], []])
    }

    @Test func undoDoesWhatItStillCanAfterSomeoneIsGone() throws {
        let people = try ["One", "Two"].map { try make(.person, "Sample \($0)") }
        _ = try log.save(draft("Both", with: people))
        _ = try log.save(draft("Alone", with: [people[0]]))
        let undo = try log.interactions(of: people[0]).map { try log.delete($0.id) }
        try test.records.archive([people[0]])
        try test.records.deleteForever([people[0]])
        for change in undo { _ = try change.applied(to: test.database) }
        // Nobody could ever find an entry with no one in it.
        #expect(try test.strings("SELECT summary FROM interaction") == ["Both"])
        #expect(try log.interactions(of: people[1]).first?.participants.map(\.id) == [people[1]])
    }

    // MARK: Search

    /// Looks in the index's own storage, because a deleted word can stay there when no search finds it.
    @Test func entriesAreFoundUntilTheyAreDeleted() throws {
        let person = try make(.person, "Sample")
        var draft = draft("Talked about zeppelins", with: [person])
        draft.details.body = "and xylophonists"
        _ = try log.save(draft)
        for word in ["zeppelins", "xylophonists"] { #expect(try test.records.rows(RecordQuery(searchText: word)).map(\.id) == [person]) }
        _ = try log.delete(try #require(log.interactions(of: person).first).id)
        for word in ["zeppelins", "xylophonists"] {
            #expect(try test.records.rows(RecordQuery(searchText: word)).isEmpty)
            #expect(try test.strings("SELECT id FROM searchIndex_data WHERE instr(block, CAST('\(word.dropFirst(3))' AS BLOB))") == [], "\(word)")
        }
    }

    @Test(.timeLimit(.minutes(1))) func anEntryLoggedSomewhereElseArrives() async throws {
        let person = try make(.person, "Sample")
        var updates = log.observeInteractions(of: person).makeAsyncIterator()
        #expect(try await updates.next() == [])
        _ = try log.save(draft(with: [person]))
        #expect(try await updates.next()?.map(\.details.summary) == ["Sample chat"])
    }
}
