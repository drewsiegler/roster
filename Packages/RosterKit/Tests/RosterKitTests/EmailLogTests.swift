import Foundation
import Testing
@testable import RosterKit

/// Finding who an email is from and to, and saving an entry with new people in it.
struct EmailLogTests {
    private let test: TestDatabase

    init() throws { test = try TestDatabase() }

    private func add(_ name: String, _ email: String? = nil, notes: String = "", kind: RecordKind = .person) throws -> String {
        let id = try test.records.create(kind, name: name).id
        if let email { try test.records.setText(email, of: .email, for: [id]) }
        if !notes.isEmpty { try test.records.setNotes(notes, for: id) }
        return id
    }

    private func names(_ emails: String...) throws -> [String: [String]] {
        try test.records.matches(withEmails: Set(emails)).mapValues { $0.map(\.name) }
    }

    private func draft(_ participants: [Participant]) -> LogDraft {
        LogDraft(details: InteractionDetails(type: .email, occurredAt: Timestamp.string(from: test.now), summary: "Zoning", body: ""), participants: participants)
    }

    private func rows() throws -> [String: String?] {
        Dictionary(uniqueKeysWithValues: try test.records.rows(RecordQuery()).map { ($0.name, $0.email) })
    }

    // MARK: Who has an address

    @Test func recordsAreFoundByTheirEmails() throws {
        _ = try add("Jordan Example", "Jordan@Example.org")
        _ = try add("Sam Sample", "sam@work.example", notes: "Met in May.\n\nOther contact info\nEmail: sam@example.org")
        _ = try add("Sample Org", "info@example.org", kind: .org)
        _ = try add("No Email", notes: "Wrote to nobody@example.org once.")
        #expect(try names("jordan@example.org", "SAM@example.org", "info@example.org", "nobody@example.org", "other@example.org")
            == ["jordan@example.org": ["Jordan Example"], "sam@example.org": ["Sam Sample"], "info@example.org": ["Sample Org"]])
    }

    @Test func theArchiveIsLeftOut() throws {
        let id = try add("Jordan Example", "jordan@example.org")
        _ = try test.records.archive([id])
        #expect(try names("jordan@example.org").isEmpty)
    }

    @Test func aSharedAddressFindsEveryoneWithIt() throws {
        _ = try add("Sam Sample", "home@example.org")
        _ = try add("Jordan Example", "HOME@example.org")
        #expect(try names("home@example.org") == ["home@example.org": ["Jordan Example", "Sam Sample"]])
    }

    @Test func whoeverIsClearIsSortedFromTheRest() throws {
        let jordan = try add("Jordan Example", "jordan@example.org", notes: "Other contact info\nEmail: jj@example.org")
        let sam = try add("Sam Sample", "home@example.org"), riley = try add("Riley Test", "home@example.org")
        let email = try EmailHeaders(head: Data("From: Jordan@example.org\nTo: jj@example.org, home@example.org, New One <new@example.org>\n".utf8))
        let (ids, left) = EmailQuestions.sorting(email, found: try test.records.matches(withEmails: Set(email.people.map(\.address))))
        #expect(ids == [jordan])
        #expect(left.strangers == [.init(name: "New One", address: "new@example.org")] && left.isMissingDate)
        #expect(left.shared == [.init(address: "home@example.org", recordIDs: [riley, sam])])
    }

    // MARK: Saving

    @Test func aNewPersonKeepsTheAddress() throws {
        _ = try test.interactions.save(draft([
            .new(.person, name: "Casey Park", email: " casey@example.org "), .new(.person, name: "Casey Park", email: "other@example.org"),
            .new(.event, name: "Sample Rally", email: "rally@example.org"),
        ]))
        let made = try test.records.rows(RecordQuery())
        #expect(made.filter { $0.name == "Casey Park" }.compactMap(\.email).sorted() == ["casey@example.org", "other@example.org"])
        #expect(made.first { $0.name == "Sample Rally" }?.email == nil)
        #expect(try names("casey@example.org").count == 1)
    }

    /// People made along with an entry used to stay behind when it was undone.
    @Test func undoTakesBackWhoeverWasAddedWithTheEntry() throws {
        let jordan = try add("Jordan Example")
        var entry = draft([.record(jordan), .new(.person, name: "Casey Park", email: "casey@example.org"), .new(.event, name: "Sample Rally")])
        entry.followUp = FollowUp(on: "2027-02-01")
        entry.followUpFor = Set(entry.participants)
        entry.addsAttendees = true
        let undo = try test.interactions.save(entry)
        #expect(try rows().keys.sorted() == ["Casey Park", "Jordan Example", "Sample Rally"])
        let redo = try undo.applied(to: test.database)
        #expect(try rows().keys.sorted() == ["Jordan Example"])
        #expect(try test.interactions.interactions(of: jordan).isEmpty && test.links.links(of: jordan).isEmpty)
        let again = try redo.applied(to: test.database)
        #expect(try rows()["Casey Park"] == "casey@example.org")
        #expect(try test.interactions.interactions(of: jordan).first?.participants.count == 3 && test.links.links(of: jordan).count == 1)
        _ = try again.applied(to: test.database)
        #expect(try rows().keys.sorted() == ["Jordan Example"])
    }

    // MARK: If Roster locks

    @Test func anEmailsQuestionsAreKeptWithTheDraft() throws {
        var entry = draft([.new(.person, name: "Casey Park", email: "casey@example.org")])
        entry.email = EmailQuestions(
            strangers: [.init(name: nil, address: "new@example.org")], shared: [.init(address: "home@example.org", recordIDs: ["a", "b"])], isMissingDate: true)
        try test.drafts.save(entry)
        #expect(try test.drafts.load() == entry)
    }

    /// One that was kept before entries could come from an email.
    @Test func anOlderDraftStillOpens() throws {
        let json = #"{"details":{"type":"call","occurredAt":"now","summary":"Hi","body":""},"participants":[{"new":{"_0":"person","name":"Casey Park"}},{"record":{"_0":"a"}}],"followUpFor":[],"addsAttendees":true,"unfinishedName":"","isAboutFollowUp":false}"#
        let draft = try JSONDecoder().decode(LogDraft.self, from: Data(json.utf8))
        #expect(draft.participants == [.new(.person, name: "Casey Park"), .record("a")] && draft.email == nil)
    }
}
