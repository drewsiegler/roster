import Foundation
import RosterKit
import Testing
@testable import Roster

@MainActor
struct LinksModelTests {
    private let vault: TestVault
    private let person: String
    private let org: String

    init() throws {
        vault = try TestVault()
        person = try vault.records.create(.person, name: "Sample Person").id
        org = try vault.records.create(.org, name: "Sample Org").id
        try vault.link([person], .memberOf, org)
    }

    private func open(_ id: String, in section: RecordsModel.Section = .kind(.person)) async throws -> RecordsModel {
        let records = RecordsModel(database: vault.database)
        records.section = section
        #expect(try await eventually { records.rows.contains { $0.id == id } })
        records.selection = [id]
        return records
    }

    @Test func theLinksFollowTheSelection() async throws {
        let records = try await open(person)
        // Right away, so the section doesn't fill in a moment later.
        #expect(records.links.map(\.other.name) == ["Sample Org"])
        records.selection = []
        #expect(records.links.isEmpty)
        records.section = .kind(.org)
        records.selection = [org]
        #expect(records.links.map(\.label.text) == ["members"])
    }

    @Test func linksMadeElsewhereShowUp() async throws {
        let records = try await open(person)
        let other = try vault.records.create(.org, name: "Another Org").id
        try vault.link([person], .memberOf, other)
        #expect(try await eventually { records.links.count == 2 })
        try vault.records.setText("Renamed", of: .name, for: [other])
        #expect(try await eventually { records.links.map(\.other.name) == ["Renamed", "Sample Org"] })
    }

    @Test func lockingForgetsTheLinks() async throws {
        let records = try await open(person)
        records.open(org)
        records.close()
        #expect(records.links.isEmpty && records.history.back.isEmpty && records.history.forward.isEmpty)
    }

    // MARK: Editing

    @Test func editingALinkSaysWhatIsWrong() async throws {
        let records = try await open(person)
        let link = try #require(records.links.first)
        func problem(_ change: (inout LinkDraft) -> Void) -> String? {
            var draft = LinkDraft(link.details)
            change(&draft)
            return records.updateLink(link.id, to: draft)
        }
        #expect(problem { $0.started = "someday" }?.hasPrefix("Type a date like ") == true)
        let backwards = LinkDraft(LinkDetails(startedOn: "2026-02-01", endedOn: "2026-01-31"))
        #expect(problem { $0 = backwards } == "The end date is before the start date. Change one of them.")
        #expect(records.links == [link])
        #expect(problem { $0.role = "co-chair" } == nil)
        #expect(records.links.first?.details.role == "co-chair")
    }

    @Test func aLinkCannotBeMadeCurrentTwice() async throws {
        let records = try await open(person)
        #expect(records.updateLink(records.links[0].id, to: LinkDraft(LinkDetails(isCurrent: false))) == nil)
        try vault.link([person], .memberOf, org)
        #expect(try await eventually { records.links.count == 2 })
        let past = try #require(records.links.first { !$0.details.isCurrent })
        #expect(records.updateLink(past.id, to: LinkDraft()) == "These two already have a current link like this. Edit that one instead.")
    }

    /// Dates are shown the way Drew types them, so opening the sheet and saving changes nothing.
    @Test func detailsSurviveTheEditSheet() throws {
        let details = LinkDetails(role: "chair", startedOn: "2025-02-28", endedOn: "2026-12-01", note: "Two\nlines", isCurrent: false)
        #expect(try LinkDraft(details).details == details)
        #expect(try LinkDraft(LinkDetails()).details == LinkDetails())
        #expect(throws: LinkError.invalidDate) { try LinkDraft(started: "x").details }
    }

    @Test func undoPutsALinkBackAndStaysOnTheRecord() async throws {
        let friend = try vault.records.create(.person, name: "Sample Friend").id
        try vault.link([person], .knows, friend)
        let records = try await open(person)
        let undo = UndoManager()
        undo.groupsByEvent = false
        records.undoManager = undo
        let before = records.links
        let knows = try #require(before.first { $0.other.id == friend })

        #expect(records.updateLink(knows.id, to: LinkDraft(LinkDetails(role: "neighbor"))) == nil)
        #expect(undo.undoActionName == "Link Change")
        records.removeLinks([knows.id])
        #expect(undo.undoActionName == "Remove Link")
        #expect(records.links.count == 1)
        undo.undo()
        #expect(records.links.contains { $0.details.role == "neighbor" })
        undo.undo()
        #expect(records.links == before)
        undo.redo()
        #expect(records.links.contains { $0.details.role == "neighbor" })
        // Both people changed, and both are in this list, but Drew was looking at one of them.
        #expect(records.selection == [person])
    }

    // MARK: Groups

    /// Links a record to a new person, read from the record. Their name is in the result.
    private func link(_ id: String, _ type: BuiltInLinkType, _ name: String, isForward: Bool = true, _ details: LinkDetails = LinkDetails()) throws {
        let label = try #require(try vault.links.types().first { $0.id == type.id }).label(isForward: isForward)
        try vault.links.link([id], to: .new(.person, name: name), as: label, details)
    }

    @Test func linksAreGroupedByLabelWithPastOnesApart() throws {
        try link(person, .introduced, "E", isForward: false)
        try link(person, .introduced, "D")
        try link(person, .knows, "C")
        try link(person, .knows, "B", LinkDetails(endedOn: "2020-01-01"))
        try link(person, .knows, "A")
        try link(person, .relatedTo, "F", LinkDetails(isCurrent: false))
        let groups = LinkGroups(try vault.links.links(of: person), today: "2026-12-19")
        #expect(groups.current.map(\.label.text) == ["member of", "knows", "introduced", "introduced by"])
        #expect(groups.current.map { $0.links.map(\.other.name) } == [["Sample Org"], ["A", "C"], ["D"], ["E"]])
        #expect(groups.past.map(\.other.name) == ["B", "F"])
    }

    /// Drew can add a "member of" for orgs in a coalition, and it reads like the one for people.
    @Test func labelsThatReadTheSameAreOneGroup() throws {
        let coalition = try vault.records.create(.org, name: "Coalition").id
        let type = try vault.links.addType(name: "member of", inverseName: "members", isSymmetric: false, fromKinds: [.org], toKinds: [.org])
        try vault.link([person], .memberOf, coalition)
        try vault.link([coalition], .coalitionPartner, try vault.records.create(.org, name: "Partner Org").id)
        try vault.links.link([org], to: .record(coalition), as: type.label(isForward: true), LinkDetails())
        let groups = LinkGroups(try vault.links.links(of: coalition)).current
        #expect(groups.map(\.label.text) == ["members", "coalition partner"])
        #expect(groups[0].links.map(\.other.id) == [person, org])
    }

    /// Who came is the point of an event.
    @Test func attendeesComeFirstOnAnEvent() throws {
        let event = try vault.records.create(.event, name: "Sample Event").id
        try link(event, .relatedTo, "A")
        try link(event, .hosted, "B", isForward: false)
        try link(event, .attended, "C", isForward: false)
        #expect(LinkGroups(try vault.links.links(of: event)).current.map(\.label.text) == ["attendees", "hosted by", "related to"])
    }

    @Test func aLinkSaysWhenItWas() {
        func text(_ started: String?, _ ended: String?) -> String? { LinkDetails(startedOn: started, endedOn: ended).dates }
        let (start, end) = (TypedDate.text(Timestamp.date(fromDay: "2025-01-02")!, isDay: true), TypedDate.text(Timestamp.date(fromDay: "2026-03-04")!, isDay: true))
        #expect(text(nil, nil) == nil)
        #expect(text("2025-01-02", nil) == "since \(start)")
        #expect(text(nil, "2026-03-04") == "until \(end)")
        #expect(text("2025-01-02", "2026-03-04") == "\(start) – \(end)")
    }
}
