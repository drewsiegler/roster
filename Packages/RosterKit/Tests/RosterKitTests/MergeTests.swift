import Foundation
import Testing
@testable import RosterKit

struct MergeTests {
    private let test: TestDatabase
    /// The same person three times, the oldest first.
    private let a: String, b: String, c: String
    private let union: String, rent: String

    init() throws {
        test = try TestDatabase()
        a = try test.records.create(.person, name: "Jordan Lee").id
        test.advanceClock()
        b = try test.records.create(.person, name: "Jordan Lee").id
        test.advanceClock()
        c = try test.records.create(.person, name: "Jordan Lee").id
        union = try test.records.create(.org, name: "Example Union").id
        rent = try test.records.create(.issue, name: "Rent").id
        test.advanceClock()
    }

    private func record(_ id: String) throws -> Record { try #require(try test.records.record(id: id)) }

    private func set(_ field: RecordField, _ text: String, of id: String) throws { try test.records.setText(text, of: field, for: [id]) }

    @discardableResult
    private func merge(_ ids: [String], into kept: String? = nil, choosing choices: [ColumnID: String] = [:]) throws -> RowsChange {
        try test.merges.merge(Merge(ids: ids, kept: kept ?? ids[0], choices: choices))
    }

    /// Every table but the search index, which can store the same words in more than one way.
    private func tables() throws -> [String: [String]] { try test.database.everything().filter { !$0.key.hasPrefix("search") } }

    // MARK: Fields

    @Test func whatOnlyOneOfThemHasIsFilledIn() throws {
        try set(.email, "jordan@example.org", of: a)
        try set(.phone, "555-010-0199", of: b)
        try set(.pronouns, "they/them", of: b)
        try set(.address, "1 Example St", of: c)
        try set(.sortName, "Lee, Jordan", of: c)
        try test.records.setEngagement(2, for: [c])
        #expect(try test.merges.preview(Merge(ids: [a, b, c], kept: a)).conflicts.isEmpty)
        try merge([a, b, c])
        let kept = try record(a)
        #expect(kept.email == "jordan@example.org" && kept.phone == "555-010-0199" && kept.pronouns == "they/them")
        #expect(kept.address == "1 Example St" && kept.sortName == "Lee, Jordan" && kept.engagementRank == 2)
        #expect(kept.notes == "")
    }

    @Test func theKeptRecordWinsUnlessDrewChooses() throws {
        try set(.pronouns, "she/her", of: a)
        try set(.pronouns, "they/them", of: b)
        try test.records.setEngagement(1, for: [a])
        try test.records.setEngagement(3, for: [b])
        let preview = try test.merges.preview(Merge(ids: [a, b, c], kept: a))
        #expect(preview.conflicts.map(\.column) == [.field(.pronouns), .field(.engagement)])
        #expect(preview.conflicts.map(\.values) == [[a: "she/her", b: "they/them"], [a: "1", b: "3"]])
        #expect(preview.records.map(\.id) == [a, b, c])
        try merge([a, b, c], choosing: [.field(.engagement): b])
        #expect(try record(a).pronouns == "she/her")
        #expect(try record(a).engagementRank == 3)
        // Her other pronouns are in the Archive, and the engagement she had is only here.
        let level = try #require(try test.records.engagementLevels(for: .person).first { $0.rank == 1 }).name
        #expect(try record(a).notes == "Replaced in a merge\nEngagement: \(level)")
        #expect(try record(b).pronouns == "they/them")
    }

    @Test func aBlankOnTheKeptRecordIsFilledFromTheFirstThatHasIt() throws {
        try set(.email, "b@example.org", of: b)
        try set(.email, "c@example.org", of: c)
        #expect(try test.merges.preview(Merge(ids: [a, b, c], kept: a)).conflicts.map(\.values) == [[b: "b@example.org", c: "c@example.org"]])
        try merge([a, b, c])
        #expect(try record(a).email == "b@example.org")
        #expect(try record(a).notes == "Other contact info\nEmail: c@example.org")
    }

    @Test func namesAndContactInfoThatWerentChosenGoInTheNotes() throws {
        try set(.name, "J. Lee", of: b)
        try set(.name, "Jordan M. Lee", of: c)
        for (field, value) in [(RecordField.email, "example.org"), (.phone, "555-010-000"), (.website, "https://example.org/"), (.address, "Example St ")] {
            for (id, mark) in [(a, "1"), (b, "2"), (c, "3")] { try set(field, field == .email ? "\(mark)@\(value)" : value + mark, of: id) }
        }
        try merge([a, b, c], choosing: [.field(.name): c, .field(.phone): b])
        let kept = try record(a)
        #expect(kept.name == "Jordan M. Lee" && kept.email == "1@example.org" && kept.phone == "555-010-0002")
        #expect(kept.notes == """
            Also known as: Jordan Lee
            Also known as: J. Lee

            Other contact info
            Email: 2@example.org
            Email: 3@example.org
            Phone: 555-010-0001
            Phone: 555-010-0003
            Website: https://example.org/2
            Website: https://example.org/3
            Address: Example St 2
            Address: Example St 3
            """)
    }

    @Test(arguments: [
        (RecordField.email, "Jordan@Example.org", "jordan@example.org"), (.phone, "+1 (555) 010-0199", "555.010.0199"),
        (.website, "https://www.example.org/", "example.org"), (.address, "1 Example  St", "1 example st"),
    ])
    func theSameThingWrittenTwoWaysIsNotAConflict(_ field: RecordField, _ first: String, _ second: String) throws {
        try set(field, first, of: a)
        try set(field, second, of: b)
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).conflicts.isEmpty)
        try merge([a, b])
        #expect(try record(a)[field] == RecordRepository.cleaned(first))
        #expect(try record(a).notes == "")
    }

    /// Each value is offered once, and the kept record's comes first.
    @Test func theChoicesForAConflict() throws {
        try set(.email, "Jordan@Example.org", of: a)
        try set(.email, "jordan@example.org", of: b)
        try set(.email, "jlee@example.org", of: c)
        let preview = try test.merges.preview(Merge(ids: [a, b, c], kept: b))
        let conflict = try #require(preview.conflicts.first)
        #expect(preview.options(for: conflict, kept: b) == [
            Merge.Option(ids: [b, a], value: "jordan@example.org"), Merge.Option(ids: [c], value: "jlee@example.org"),
        ])
        #expect(preview.options(for: conflict, kept: c).map(\.ids) == [[c], [a, b]])
    }

    /// Drew picks how it's written, but the other spelling isn't another name.
    @Test func aNameInCapitalsIsAConflictButNotAnotherName() throws {
        try set(.name, "JORDAN LEE", of: b)
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).conflicts.map(\.column) == [.field(.name)])
        try merge([a, b])
        #expect(try record(a).notes == "")
    }

    @Test func aFollowUpAndItsNoteStayTogether() throws {
        try test.records.setFollowUp(FollowUp(on: "2027-02-01"), for: [a])
        try test.records.setFollowUp(FollowUp(on: "2027-03-01", note: "Ask about the hall"), for: [b])
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).conflicts.map(\.column) == [.field(.followUpOn)])
        let undo = try merge([a, b])
        #expect(try record(a).followUpOn == "2027-02-01")
        #expect(try record(a).followUpNote == nil)
        _ = try undo.applied(to: test.database)
        try merge([a, b], choosing: [.field(.followUpOn): b])
        #expect(try record(a).followUpOn == "2027-03-01")
        #expect(try record(a).followUpNote == "Ask about the hall")
    }

    @Test func anEndThatWouldComeBeforeTheStartIsLeftOut() throws {
        let (march, may) = (try test.records.create(.campaign, name: "Rent").id, try test.records.create(.campaign, name: "Rent").id)
        try set(.startsAt, "2026-05-01", of: may)
        try set(.startsAt, "2026-03-01", of: march)
        try set(.endsAt, "2026-03-31", of: march)
        let undo = try merge([may, march])
        #expect(try record(may).startsAt == "2026-05-01")
        #expect(try record(may).endsAt == nil)
        _ = try undo.applied(to: test.database)
        try merge([may, march], choosing: [.field(.startsAt): march])
        #expect(try record(may).endsAt == "2026-03-31")
    }

    // MARK: Notes

    @Test func notesAreJoinedAndTheSameTextIsntRepeated() throws {
        try test.records.setNotes("Met at the library.", for: a)
        try test.records.setNotes("Prefers texts.\n", for: b)
        try test.records.setNotes("Met at the library.", for: c)
        try merge([b, a, c])
        #expect(try record(b).notes == "Prefers texts.\n\nMet at the library.")
    }

    @Test func notesOnTheKeptRecordDontMoveWhenThereIsNothingToAdd() throws {
        let notes = "  Other contact info\n\n\nEmail: x@example.org \n"
        try test.records.setNotes(notes, for: a)
        try merge([a, b])
        #expect(try record(a).notes == notes)
    }

    @Test func theListsMoveToTheEndOfTheNotes() throws {
        try test.records.setNotes("Met Jordan.\n\nOther contact info\nEmail: x@example.org\n\nCalled twice.", for: a)
        try set(.name, "J. Lee", of: b)
        try merge([a, b])
        #expect(try record(a).notes == "Met Jordan.\n\nCalled twice.\n\nAlso known as: J. Lee\n\nOther contact info\nEmail: x@example.org")
    }

    /// The third source comes after two have been merged.
    @Test func mergingAgainAddsToTheSameLists() throws {
        for (id, mark) in [(a, "1"), (b, "2"), (c, "3")] { try set(.email, "\(mark)@example.org", of: id) }
        try set(.name, "J. Lee", of: b)
        try set(.name, "Jo Lee", of: c)
        try test.records.setNotes("Met at the library.", for: a)
        try merge([a, b])
        // Found again, under an address that's in the notes by now.
        try set(.phone, "555-010-0199", of: c)
        try test.records.setNotes("Other contact info\nEmail: 2@EXAMPLE.org\n\nOn the council", for: c)
        try merge([a, c])
        #expect(try record(a).notes == """
            Met at the library.

            On the council

            Also known as: J. Lee
            Also known as: Jo Lee

            Other contact info
            Email: 2@example.org
            Email: 3@example.org
            """)
    }

    // MARK: Tags and Drew's columns

    @Test func tagsAddUp() throws {
        try test.tags.add(["Tenant", "Donor"], to: [a])
        try test.tags.add(["donor", "Press"], to: [b])
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).tags == 1)
        try merge([a, b])
        #expect(try record(a).tags.map(\.name) == ["Donor", "Press", "Tenant"])
        #expect(try record(b).tags.map(\.name) == ["Donor", "Press"])
    }

    @Test func drewsColumnsAddUpOrHaveToBeChosen() throws {
        let languages = try test.fields.add(CustomField(
            kind: .person, name: "Languages", type: .multiChoice, choices: ["English", "Spanish", "Tagalog"].map { .init(id: $0, name: $0) }))
        let volunteer = try test.fields.add(CustomField(kind: .person, name: "Volunteer", type: .checkbox))
        let building = try test.fields.add(CustomField(kind: .person, name: "Building", type: .text))
        let unit = try test.fields.add(CustomField(kind: .person, name: "Unit", type: .number))
        try test.fields.set(languages.value(choosing: ["Spanish"]), of: languages.id, for: [a])
        try test.fields.set(languages.value(choosing: ["English", "Spanish"]), of: languages.id, for: [b])
        try test.fields.set("1", of: volunteer.id, for: [b])
        try test.fields.set("North", of: building.id, for: [a])
        try test.fields.set("South", of: building.id, for: [b])
        try test.fields.set("12", of: unit.id, for: [b])

        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).conflicts == [Merge.Conflict(column: .custom(building.id), values: [a: "North", b: "South"])])
        let undo = try merge([a, b])
        var values = try test.fields.values(ofRecord: a)
        #expect(values == [
            languages.id: languages.value(choosing: ["English", "Spanish"]), volunteer.id: "1", building.id: "North", unit.id: "12",
        ])
        #expect(try test.fields.values(ofRecord: b).count == 4)
        _ = try undo.applied(to: test.database)
        try merge([a, b], choosing: [.custom(building.id): b])
        values = try test.fields.values(ofRecord: a)
        #expect(values[building.id] == "South")
    }

    // MARK: Links

    private func label(_ type: BuiltInLinkType, isForward: Bool = true) -> LinkLabel { LinkLabel(typeID: type.id, isForward: isForward, text: "") }

    @Test func linksMoveAndTheSameLinkTwiceBecomesOne() throws {
        let tenants = try test.records.create(.org, name: "Example Tenants").id
        try test.links.link([a], to: .record(union), as: label(.memberOf), LinkDetails(role: "treasurer", note: "Since the strike"))
        try test.links.link([b], to: .record(union), as: label(.memberOf), LinkDetails(role: "co-chair", startedOn: "2021-03-01"))
        try test.links.link([b], to: .record(union), as: label(.worksAt))
        try test.links.link([b], to: .record(tenants), as: label(.memberOf))
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).links == 3)
        try merge([a, b])
        let links = try test.links.links(of: a)
        #expect(links.map(\.other.name) == ["Example Tenants", "Example Union", "Example Union"])
        #expect(links[1].details == LinkDetails(role: "treasurer", startedOn: "2021-03-01", note: "Since the strike\nAlso: co-chair"))
        #expect(try test.links.links(of: b).isEmpty)
        #expect(try test.links.links(of: union).map(\.other.id) == [a, a])
    }

    @Test func aDifferentStartAndNoteGoInTheLinksNote() throws {
        try test.links.link([a], to: .record(union), as: label(.memberOf), LinkDetails(role: "Treasurer", startedOn: "2020-01-01"))
        try test.links.link([b], to: .record(union), as: label(.memberOf), LinkDetails(role: "treasurer", startedOn: "2021-03-01", note: "Through Sam"))
        try merge([a, b])
        #expect(try test.links.links(of: a).map(\.details) == [
            LinkDetails(role: "Treasurer", startedOn: "2020-01-01", note: "Through Sam\nAlso: from 2021-03-01"),
        ])
    }

    /// Whichever way around it was made.
    @Test func aSymmetricLinkTwiceBecomesOne() throws {
        let sam = try test.records.create(.person, name: "Sam Roe").id
        try test.links.link([a], to: .record(sam), as: label(.knows))
        try test.links.link([sam], to: .record(b), as: label(.knows))
        try test.links.link([a], to: .record(sam), as: label(.introduced))
        try test.links.link([sam], to: .record(b), as: label(.introduced))
        try merge([a, b])
        #expect(try test.links.links(of: a).count == 3)
        #expect(try test.links.links(of: sam).count == 3)
    }

    @Test func pastLinksStayUnlessTheyAreExactlyTheSame() throws {
        let past = LinkDetails(role: "steward", startedOn: "2019-01-01", endedOn: "2020-01-01", isCurrent: false)
        var other = past
        other.role = "organizer"
        try test.links.link([a, b], to: .record(union), as: label(.worksAt), past)
        try test.links.link([b], to: .record(union), as: label(.worksAt), other)
        try test.links.link([b], to: .record(union), as: label(.worksAt))
        try merge([a, b])
        #expect(Set(try test.links.links(of: a).map(\.details)) == [past, other, LinkDetails()])
        #expect(try test.count("link") == 3)
    }

    @Test func aLinkBetweenThemGoes() throws {
        try test.links.link([a], to: .record(b), as: label(.knows))
        try test.links.link([b], to: .record(c), as: label(.introduced))
        try test.links.link([b], to: .record(union), as: label(.memberOf))
        let preview = try test.merges.preview(Merge(ids: [a, b, c], kept: a))
        #expect(preview.linksBetween == 2 && preview.links == 1)
        try merge([a, b, c])
        #expect(try test.links.links(of: a).map(\.other.id) == [union])
        #expect(try test.count("link") == 1)
    }

    // MARK: The log, stances and wiki notes

    @Test func logEntriesMoveAndListThePersonOnce() throws {
        let both = try test.addInteraction("Both", with: [a, b, union]), theirs = try test.addInteraction("Theirs", with: [b])
        try test.addInteraction("Someone else's", with: [union])
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).entries == 1)
        try merge([a, b])
        #expect(Set(try test.interactions.interactions(of: a).map(\.id)) == [both, theirs])
        #expect(try test.interactions.interactions(of: b).isEmpty)
        #expect(try test.count("interactionParticipant") == 4)
        #expect(try record(a).lastContactAt == "2026-12-01T00:00:00.000Z")
    }

    @Test func stancesMoveWithTheirHistoryAndTheLatestIsCurrent() throws {
        try test.stances.set(.neutral, on: rent, for: [a], day: "2026-06-01")
        try test.stances.set(.ally, on: rent, for: [a, b], day: "2026-09-01")
        test.advanceClock()
        try test.stances.set(.activeAlly, on: rent, for: [b], note: "Spoke at the hearing")
        #expect(try test.merges.preview(Merge(ids: [a, b], kept: a)).stances == 2)
        try merge([a, b])
        #expect(try test.stances.history(of: a).map(\.level) == [.activeAlly, .ally, .neutral])
        #expect(try test.stances.current(on: rent) == [a: .activeAlly])
        #expect(try test.stances.history(of: b).isEmpty)
    }

    /// Ally, then opponent, then ally again on one day is three changes, and the last one counts.
    @Test func changingBackOnOneDayIsNotARepeat() throws {
        for level in [StanceLevel.ally, .opponent, .ally] {
            try test.stances.set(level, on: rent, for: [a])
            test.advanceClock()
        }
        try merge([b, a])
        #expect(try test.stances.history(of: b).map(\.level) == [.ally, .opponent, .ally])
    }

    /// With a note, the same stance can be written down twice on one day, and merging leaves that alone.
    @Test func aRecordsOwnRepeatStays() throws {
        try test.stances.set(.ally, on: rent, for: [a], note: "Still with us")
        try test.stances.set(.ally, on: rent, for: [a], note: "Still with us")
        try merge([b, a])
        #expect(try test.stances.history(of: b).count == 2)
    }

    @Test func mergingIssuesMovesEveryonesStances() throws {
        let rents = try test.records.create(.issue, name: "Rents").id
        try test.stances.set(.ally, on: rent, for: [a, union])
        test.advanceClock()
        try test.stances.set(.opponent, on: rents, for: [a, b])
        try test.stances.set(.ally, on: rents, for: [union])
        #expect(try test.merges.preview(Merge(ids: [rent, rents], kept: rent)).stances == 3)
        let undo = try merge([rent, rents])
        #expect(try test.stances.current(on: rent) == [a: .opponent, b: .opponent, union: .ally])
        #expect(try test.stances.current(on: rents) == [:])
        #expect(try test.stances.history(of: union).count == 1)
        _ = try undo.applied(to: test.database)
        #expect(try test.stances.current(on: rent) == [a: .ally, union: .ally])
        #expect(try test.stances.current(on: rents) == [a: .opponent, b: .opponent, union: .ally])
    }

    @Test func linksToWikiNotesMove() throws {
        func add(_ path: String, to id: String) throws {
            try test.execute("INSERT INTO wikiLink VALUES (?, ?, 'Wiki', ?, '')", [UUID().uuidString, id, path])
        }
        try add("People/Jordan Lee.md", to: a)
        try add("People/Jordan Lee.md", to: b)
        try add("Meetings/May.md", to: b)
        try merge([a, b])
        #expect(try test.strings("SELECT relativePath FROM wikiLink WHERE recordId = '\(a)' ORDER BY 1") == ["Meetings/May.md", "People/Jordan Lee.md"])
        #expect(try test.count("wikiLink") == 2)
    }

    /// The same note, linked before and after the vault's folder was renamed, or with its accent written another way.
    @Test func aNoteThatBothHaveIsKeptOnceWhateverTheVaultWasCalled() throws {
        let a = try test.records.create(.person, name: "Jordan Example").id, b = try test.records.create(.person, name: "Jordan Example").id
        try test.wiki.link(a, to: WikiNote("José.md"), inVault: "Wiki")
        try test.execute("INSERT INTO wikiLink VALUES ('w2', ?, 'New Wiki', ?, '')", [b, "Jose\u{301}.md"])
        let undo = try test.merges.merge(Merge(ids: [a, b], kept: a))
        #expect(try test.wiki.links(of: a).map(\.note.title) == ["José"])
        _ = try undo.applied(to: test.database)
        #expect(try test.wiki.links(of: b).map(\.vaultName) == ["New Wiki"])
    }

    @Test func aHalfWrittenEntryNamesTheKeptRecord() throws {
        let draft = LogDraft(
            details: InteractionDetails(occurredAt: "2027-01-15T00:00:00.000Z", summary: "Half written"), participants: [.record(b), .record(union), .record(a)],
            followUp: FollowUp(on: "2027-02-01"), followUpFor: [.record(b)])
        try test.drafts.save(draft)
        let undo = try merge([a, b])
        #expect(try test.drafts.load()?.participants == [.record(a), .record(union)])
        #expect(try test.drafts.load()?.followUpFor == [.record(a)])
        // It has been saved as an entry by now, so it doesn't come back.
        try test.drafts.clear()
        _ = try undo.applied(to: test.database)
        #expect(try test.drafts.load() == nil)
    }

    @Test func theOtherDraftsNameTheKeptRecordToo() throws {
        try test.drafts.save(StanceDraft(ids: [a, b, union], note: "Half"))
        try test.drafts.save(FollowUpDraft(ids: [b], note: "Half"))
        let undo = try merge([a, b])
        #expect(try test.drafts.loadStance()?.ids == [a, union] && test.drafts.loadFollowUp()?.ids == [a])
        _ = try undo.applied(to: test.database)
        #expect(try test.drafts.loadStance()?.ids == [a, b, union] && test.drafts.loadFollowUp()?.ids == [b])
    }

    @Test func aDraftNamesTheKeptIssue() throws {
        let rent = try test.records.create(.issue, name: "Rent").id, other = try test.records.create(.issue, name: "Rents").id
        try test.drafts.save(StanceDraft(ids: [a], issueID: other, level: .ally))
        _ = try test.merges.merge(Merge(ids: [rent, other], kept: rent))
        #expect(try test.drafts.loadStance() == StanceDraft(ids: [a], issueID: rent, level: .ally))
    }

    // MARK: The records themselves

    @Test func theOthersGoToTheArchiveAsTheyWere() throws {
        try set(.email, "a@example.org", of: a)
        try set(.email, "b@example.org", of: b)
        try test.records.setNotes("Prefers texts", for: b)
        let before = try record(b), added = try record(a).createdAt, now = try record(c).updatedAt
        test.advanceClock()
        try merge([b, a])
        #expect(try record(b).createdAt == added)
        #expect(try record(b).updatedAt > now)
        let left = try record(a)
        #expect(left.archivedAt == (try record(b).updatedAt))
        #expect(left.email == "a@example.org" && left.name == "Jordan Lee" && left.notes == "")
        #expect(before.archivedAt == nil)
        #expect(try record(b).archivedAt == nil)
        #expect(try record(c).archivedAt == nil)
    }

    @Test func searchFindsTheKeptRecordByWhatTheOthersSaid() throws {
        try set(.name, "Zephyrine Lee", of: b)
        try test.records.setNotes("Quixotic", for: b)
        try merge([a, b])
        for word in ["zephyrine", "quixotic"] {
            #expect(try test.records.rows(RecordQuery(searchText: word)).map(\.id) == [a], "\(word)")
        }
    }

    @Test func nothingIsLost() throws {
        let field = try test.fields.add(CustomField(kind: .person, name: "Building", type: .text))
        let fields: [RecordField] = [.name, .sortName, .pronouns, .email, .phone, .website, .address]
        var values: [String] = []
        for (number, id) in [a, b, c].enumerated() {
            for value in fields { try set(value, "\(value.rawValue)\(number)", of: id); values.append("\(value.rawValue)\(number)") }
            try test.fields.set("building\(number)", of: field.id, for: [id])
            try test.records.setNotes("notes\(number)", for: id)
            try test.tags.add(["tag\(number)"], to: [id])
            try test.records.setFollowUp(FollowUp(on: "2027-02-0\(number + 1)", note: "followUp\(number)"), for: [id])
            try test.links.link([id], to: .record(union), as: label(.memberOf), LinkDetails(role: "role\(number)", startedOn: "2020-01-0\(number + 1)", note: "link\(number)"))
            try test.stances.set(.ally, on: rent, for: [id], note: "stance\(number)")
            try test.addInteraction("entry\(number)", with: [id])
            values += ["building\(number)", "notes\(number)", "tag\(number)", "followUp\(number)", "2027-02-0\(number + 1)"]
            values += ["role\(number)", "2020-01-0\(number + 1)", "link\(number)", "stance\(number)", "entry\(number)"]
        }
        try merge([a, b, c])
        let everything = try tables().values.joined().joined(separator: "\n")
        for value in values { #expect(everything.contains(value), "\(value)") }
        // All of this has to be on the one that's kept, and not only in the Archive.
        let kept = try record(a), link = try #require(try test.links.links(of: a).first?.details.note)
        for number in 1...2 {
            for field in ["name", "email", "phone", "website", "address", "notes"] { #expect(kept.notes.contains("\(field)\(number)")) }
            #expect(link.contains("role\(number)") && link.contains("2020-01-0\(number + 1)") && link.contains("link\(number)"))
        }
        #expect(kept.tags.count == 3)
        #expect(try test.stances.history(of: a).count == 3)
        #expect(try test.interactions.interactions(of: a).count == 3)
    }

    /// The kept record isn't in the Archive, so its notes are the only place left for what Drew replaces.
    @Test func whatIsReplacedOnTheKeptRecordGoesInItsNotes() throws {
        let story = try test.fields.add(CustomField(kind: .person, name: "Background", type: .longText))
        let side = try test.fields.add(CustomField(kind: .person, name: "Side of Town", type: .choice, choices: [.init(name: "East"), .init(name: "West")]))
        for (id, word, number) in [(a, "KEPT", 1), (b, "OTHER", 3)] {
            try test.fields.set("\(word) story", of: story.id, for: [id])
            try test.fields.set(side.choices[number / 2].id, of: side.id, for: [id])
            try set(.pronouns, "\(word) pronouns", of: id)
            try test.records.setEngagement(number, for: [id])
            try test.records.setFollowUp(FollowUp(on: "2027-02-0\(number)", note: "\(word) follow-up"), for: [id])
            try test.records.setNotes("\(word) notes", for: id)
        }
        let before = try tables(), level = try #require(try test.records.engagementLevels(for: .person).first { $0.rank == 1 }).name
        let columns: [ColumnID] = [.custom(story.id), .custom(side.id), .field(.pronouns), .field(.engagement), .field(.followUpOn)]
        let undo = try merge([a, b], choosing: Dictionary(uniqueKeysWithValues: columns.map { ($0, b) }))
        let kept = try record(a), day = try #require(Timestamp.date(fromDay: "2027-02-01")).formatted(date: .abbreviated, time: .omitted)
        #expect(kept.pronouns == "OTHER pronouns" && kept.engagementRank == 3)
        #expect(kept.notes == """
            KEPT notes

            OTHER notes

            Replaced in a merge
            Pronouns: KEPT pronouns
            Engagement: \(level)
            Follow-up: \(day), KEPT follow-up
            Background: KEPT story
            Side of Town: East
            """)
        _ = try undo.applied(to: test.database)
        #expect(try tables() == before)
    }

    @Test func whatIsOnlyFilledInOrLeftBehindIsntCalledReplaced() throws {
        try set(.website, "example.org", of: b)
        try set(.name, "Jordan M. Lee", of: b)
        try set(.sortName, "Lee, Jordan", of: a)
        try set(.sortName, "Lee, Jordan M.", of: b)
        try set(.pronouns, "she/her", of: a)
        try set(.pronouns, "they/them", of: b)
        // The website was blank, the pronouns stay, and the old sort name is only the old name again.
        try merge([a, b], choosing: [.field(.name): b, .field(.sortName): b])
        #expect(try record(a).notes == "Also known as: Jordan Lee")
    }

    @Test func choosingTheSameValueReplacesNothing() throws {
        for id in [a, b] {
            try set(.pronouns, "they/them", of: id)
            try test.records.setEngagement(2, for: [id])
            try test.records.setFollowUp(FollowUp(on: "2027-02-01", note: "Call"), for: [id])
        }
        try merge([a, b], choosing: [.field(.pronouns): b, .field(.engagement): b, .field(.followUpOn): b])
        #expect(try record(a).notes == "")
    }

    @Test func anEndThatGoesWithAnotherStartIsInTheNotes() throws {
        let (first, second) = (try test.records.create(.campaign, name: "Rent Strike").id, try test.records.create(.campaign, name: "Rent Strike").id)
        try set(.startsAt, "2026-03-01", of: first)
        try set(.endsAt, "2026-03-31", of: first)
        try set(.startsAt, "2026-05-01", of: second)
        try merge([first, second], choosing: [.field(.startsAt): second])
        let kept = try record(first)
        func shown(_ day: String) throws -> String { try #require(Timestamp.date(fromDay: day)).formatted(date: .abbreviated, time: .omitted) }
        #expect(kept.startsAt == "2026-05-01" && kept.endsAt == nil)
        #expect(kept.notes == "Replaced in a merge\nStarts: \(try shown("2026-03-01"))\nEnds: \(try shown("2026-03-31"))")
    }

    @Test func aMergeRemembersWhoIsntTheSame() throws {
        try test.merges.keepApart([a, b])
        // The new one is the one kept.
        let undo = try merge([c, a])
        #expect(try test.merges.duplicates(of: .person).isEmpty)
        _ = try undo.applied(to: test.database)
        #expect(try test.count("notDuplicate") == 1)
        // And the other way around, where it knows already, so undo leaves that alone.
        let other = try merge([a, c])
        #expect(try test.merges.duplicates(of: .person).isEmpty && test.count("notDuplicate") == 1)
        _ = try other.applied(to: test.database)
        #expect(try test.count("notDuplicate") == 1)
    }

    // MARK: Undo

    private func fillIn() throws {
        let field = try test.fields.add(CustomField(kind: .person, name: "Building", type: .text))
        for (number, id) in [a, b, c].enumerated() {
            try set(.email, "\(number)@example.org", of: id)
            try test.tags.add(["tag\(number)"], to: [id])
            if number > 0 { try test.fields.set("building\(number)", of: field.id, for: [id]) }
            try test.links.link([id], to: .record(union), as: label(.memberOf), LinkDetails(role: "role\(number)"))
            try test.stances.set(.ally, on: rent, for: [id])
        }
        try test.links.link([a], to: .record(b), as: label(.knows))
        try test.addInteraction("All of them", with: [a, b, c])
        test.advanceClock()
    }

    @Test func undoAndRedoLeaveEverythingAsItWas() throws {
        try fillIn()
        let before = try tables()
        let undo = try merge([a, b, c])
        let after = try tables()
        #expect(before != after)
        #expect(undo.recordIDs == [a, b, c] && !undo.isEmpty)
        let redo = try undo.applied(to: test.database)
        #expect(try tables() == before)
        #expect(redo.recordIDs == [a, b, c])
        #expect(try test.records.rows(RecordQuery(searchText: "building2")).map(\.id) == [c])
        let undoAgain = try redo.applied(to: test.database)
        #expect(try tables() == after)
        #expect(undoAgain == undo)
        _ = try undoAgain.applied(to: test.database)
        #expect(try tables() == before)
    }

    /// Undo takes the later change off first.
    @Test func undoAfterALaterChangeToTheKeptRecord() throws {
        try fillIn()
        let before = try tables()
        let merged = try merge([a, b, c])
        let details = InteractionDetails(occurredAt: "2027-01-10T00:00:00.000Z", summary: "Later")
        let logged = try test.interactions.save(LogDraft(details: details, participants: [.record(a)]))
        let linked = try test.links.link([a], to: .record(union), as: label(.worksAt))
        let (redoLink, redoLog) = (try linked.applied(to: test.database), try logged.applied(to: test.database))
        let redo = try merged.applied(to: test.database)
        // Adding and taking away a link moves the date its records were changed, as it always has.
        func dateless(_ tables: [String: [String]]) -> [String: [String]] { tables.filter { $0.key != "record" } }
        #expect(dateless(try tables()) == dateless(before))
        for change in [redo, redoLog, redoLink] as [any UndoableChange] { _ = try change.applied(to: test.database) }
        #expect(try test.interactions.interactions(of: a).count == 2)
    }

    /// Settings can delete a column or a choice at any time, and that can't be undone.
    @Test func undoLeavesOutColumnsAndChoicesThatAreGone() throws {
        var choice = try test.fields.add(CustomField(
            kind: .person, name: "Shift", type: .multiChoice, choices: ["Day", "Night"].map { .init(id: $0, name: $0) }))
        let gone = try test.fields.add(CustomField(kind: .person, name: "Building", type: .text))
        try test.fields.set("North", of: gone.id, for: [b])
        try test.fields.set(choice.value(choosing: ["Day"]), of: choice.id, for: [a])
        try test.fields.set(choice.value(choosing: ["Night"]), of: choice.id, for: [b])
        let redo = try merge([a, b]).applied(to: test.database)
        try test.fields.delete(gone.id)
        choice.choices.removeLast()
        choice = try test.fields.save(choice, losingChoices: true)
        let undo = try redo.applied(to: test.database)
        #expect(try record(b).archivedAt != nil)
        #expect(try test.fields.values(ofRecord: a) == [choice.id: choice.value(choosing: ["Day"])!])
        _ = try undo.applied(to: test.database)
        #expect(try record(b).archivedAt == nil)
    }

    // MARK: What to merge

    @Test func theFullestIsSuggestedAndThenTheOldest() throws {
        #expect(try test.merges.suggested([c, b, a]) == Merge(ids: [c, b, a], kept: a))
        try set(.email, "b@example.org", of: b)
        #expect(try test.merges.suggested([a, b, c]).kept == b)
        try set(.email, "c@example.org", of: c)
        try test.records.setNotes("Notes", for: c)
        #expect(try test.merges.suggested([a, b, c, c]) == Merge(ids: [a, b, c], kept: c))
    }

    @Test func whatCantBeMerged() throws {
        func error(_ ids: [String]) -> MergeError? {
            func caught(_ work: () throws -> Void) -> MergeError? { do { try work(); return nil } catch { return error as? MergeError } }
            let merge = Merge(ids: ids, kept: ids.first ?? "")
            let errors = [caught { _ = try test.merges.suggested(ids) }, caught { _ = try test.merges.preview(merge) }, caught { _ = try test.merges.merge(merge) }]
            #expect(Set(errors).count == 1)
            return errors[0]
        }
        let before = try tables()
        #expect(error([a]) == .needsTwo)
        #expect(error([a, a]) == .needsTwo)
        #expect(error([a, union]) == .differentKinds)
        #expect(error([a, "nobody"]) == .gone)
        #expect(try tables() == before)
        #expect(throws: MergeError.gone) { try test.merges.merge(Merge(ids: [a, b], kept: c)) }
        let many = try (0..<9).map { try test.records.create(.person, name: "Person \($0)").id }
        #expect(error([a, b] + many) == .tooMany)
        try test.records.archive([b])
        #expect(error([a, b]) == .archived)
        #expect(error([a, c] + many.dropLast()) == nil)
    }
}
