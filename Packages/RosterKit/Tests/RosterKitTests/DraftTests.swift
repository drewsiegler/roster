import Foundation
import Testing
@testable import RosterKit

struct DraftTests {
    private let test: TestDatabase
    private let person: String
    private let draft: LogDraft

    init() throws {
        test = try TestDatabase()
        person = try test.records.create(.person, name: "Sample").id
        draft = LogDraft(
            details: InteractionDetails(type: .call, occurredAt: "2027-01-14T20:00:00.000Z", summary: "Half a tho", body: "Line\nLine"),
            participants: [.record(person), .new(.org, name: "Sample Org")], followUp: FollowUp(on: "2027-02-01", note: "Call"),
            followUpFor: [.record(person)], addsAttendees: true, unfinishedName: "Half a na", isAboutFollowUp: true)
    }

    @Test func itComesBackJustAsItWas() throws {
        #expect(try test.drafts.load() == nil)
        try test.drafts.save(draft)
        #expect(try test.drafts.load() == draft)
        var second = draft
        second.details.summary = "Half a thought"
        try test.drafts.save(second)
        #expect(try test.drafts.load() == second)
        #expect(try test.count("draft") == 1)
        try test.drafts.clear()
        #expect(try test.drafts.load() == nil)
        #expect(try test.count("draft") == 0)
    }

    /// Text in a date field can be half a date too, and it's kept as it was typed.
    @Test func datesDoNotHaveToMakeSense() throws {
        var half = draft
        half.details.occurredAt = "12/"
        half.followUp = FollowUp(on: "")
        try test.drafts.save(half)
        #expect(try test.drafts.load() == half)
    }

    @Test func whoeverIsGoneIsLeftOut() throws {
        var both = draft
        let other = try test.records.create(.person, name: "Sample Two").id
        both.participants.append(.record(other))
        both.followUpFor = [.record(person), .record(other)]
        try test.drafts.save(both)
        try test.records.archive([person])
        // Someone in the Archive was still there.
        #expect(try test.drafts.load() == both)
        try test.records.deleteForever([person])
        let left = try #require(try test.drafts.load())
        #expect(left.participants == [.new(.org, name: "Sample Org"), .record(other)])
        #expect(left.followUpFor == [.record(other)])
    }

    @Test func editsToADeletedEntryBecomeANewOne() throws {
        _ = try test.interactions.save(draft)
        var edit = draft
        edit.editing = try #require(test.interactions.interactions(of: person).first).id
        try test.drafts.save(edit)
        #expect(try test.drafts.load()?.editing == edit.editing)
        _ = try test.interactions.delete(edit.editing!)
        #expect(try test.drafts.load() == draft)
    }

    @Test func oneThatCannotBeReadIsNoDraft() throws {
        try test.execute("INSERT INTO draft VALUES ('log', '{'), ('stance', '{'), ('followUp', '{')")
        #expect(try test.drafts.load() == nil && test.drafts.loadStance() == nil && test.drafts.loadFollowUp() == nil)
    }

    // MARK: Stances and follow-ups

    @Test func eachSheetHasItsOwn() throws {
        let issue = try test.records.create(.issue, name: "Sample Issue").id
        let stance = StanceDraft(ids: [person], issueID: issue, level: .activeOpponent, day: "12/", note: "Signed the le")
        let followUp = FollowUpDraft(ids: [person], day: "12/", note: "Bring fly")
        try test.drafts.save(draft)
        try test.drafts.save(stance)
        try test.drafts.save(followUp)
        #expect(try test.drafts.load() == draft && test.drafts.loadStance() == stance && test.drafts.loadFollowUp() == followUp)
        try test.drafts.clear(.stance)
        #expect(try test.drafts.load() == draft && test.drafts.loadStance() == nil && test.drafts.loadFollowUp() == followUp)
        try test.drafts.clear(.followUp)
        #expect(try test.drafts.load() == draft && test.drafts.loadFollowUp() == nil)
    }

    @Test func aDraftLeavesOutWhoeverWasDeleted() throws {
        let other = try test.records.create(.person, name: "Sample Two").id
        try test.drafts.save(StanceDraft(ids: [person, other], note: "Half"))
        try test.drafts.save(FollowUpDraft(ids: [person, other], note: "Half"))
        try test.records.archive([person, other])
        #expect(try test.drafts.loadStance()?.ids == [person, other] && test.drafts.loadFollowUp()?.ids == [person, other])
        try test.records.deleteForever([person])
        #expect(try test.drafts.loadStance() == StanceDraft(ids: [other], note: "Half"))
        #expect(try test.drafts.loadFollowUp() == FollowUpDraft(ids: [other], note: "Half"))
        // With nobody left, there's nothing to go back to.
        try test.records.deleteForever([other])
        #expect(try test.drafts.loadStance() == nil && test.drafts.loadFollowUp() == nil)
    }

    @Test func aNewIssuesNameIsKept() throws {
        let draft = StanceDraft(ids: [person], newIssue: "Library Ho", level: .ally)
        try test.drafts.save(draft)
        #expect(try test.drafts.loadStance() == draft)
    }

    @Test func aDraftForADeletedIssueAsksForOne() throws {
        let issue = try test.records.create(.issue, name: "Sample Issue").id
        try test.drafts.save(StanceDraft(ids: [person], issueID: issue, level: .ally, day: "12/1", note: "Half"))
        try test.records.archive([issue])
        #expect(try test.drafts.loadStance()?.issueID == issue)
        try test.records.deleteForever([issue])
        #expect(try test.drafts.loadStance() == StanceDraft(ids: [person], day: "12/1", note: "Half"))
    }
}
