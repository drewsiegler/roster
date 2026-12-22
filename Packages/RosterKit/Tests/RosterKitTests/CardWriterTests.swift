import Foundation
import Testing
@testable import RosterKit

/// File → Export vCards…: contact cards to hand to other people or apps, so what they leave out matters most.
struct CardWriterTests {
    private let test: TestDatabase

    init() throws { test = try TestDatabase() }

    private func label(_ type: BuiltInLinkType) throws -> LinkLabel {
        let types = try test.links.types()
        return try #require(types.first { $0.id == type.id }).label(isForward: true)
    }

    private func link(_ person: String, _ type: BuiltInLinkType, _ org: String, _ details: LinkDetails = LinkDetails()) throws {
        let label = try label(type)
        _ = try test.links.link([person], to: .new(.org, name: org), as: label, details)
    }

    private func text(_ people: [CardWriter.Person], includingNotes: Bool = false) -> String {
        String(decoding: CardWriter.file(people, includingNotes: includingNotes), as: UTF8.self)
    }

    private func lines(_ people: [CardWriter.Person], includingNotes: Bool = false) -> [String] {
        text(people, includingNotes: includingNotes).components(separatedBy: "\r\n")
    }

    private func readBack(_ people: [CardWriter.Person], includingNotes: Bool = false) throws -> [ImportedRecord] {
        let label = try label(.worksAt)
        let cards = try ContactCards.records(in: [CardWriter.file(people, includingNotes: includingNotes)], orgLabel: label)
        #expect(cards.damaged == 0)
        return cards.records
    }

    /// A person with something in every place Roster keeps anything.
    private func makeEverything() throws -> String {
        let id = try test.records.create(.person, name: "Jordan Example").id
        for (field, value) in [
            (RecordField.sortName, "Example, Jordan"), (.pronouns, "xe/xem"), (.email, "jordan@example.org"),
            (.phone, "555-010-0101"), (.website, "https://example.org/jordan"), (.address, "1 Example Way, Springfield"),
        ] { _ = try test.records.setText(value, of: field, for: [id]) }
        _ = try test.records.setNotes("Znotes", for: id)
        _ = try test.tags.add(["ztag"], to: [id])
        _ = try test.records.setEngagement(4, for: [id])
        let column = try test.fields.add(CustomField(kind: .person, name: "Zcolumn", type: .text))
        _ = try test.fields.set("Zvalue", of: column.id, for: [id])
        let issue = try test.records.create(.issue, name: "Zissue").id
        _ = try test.stances.set(.opponent, on: issue, for: [id])
        _ = try test.records.setFollowUp(FollowUp(on: "2027-02-01", note: "Zfollowup"), for: [id])
        _ = try test.interactions.save(LogDraft(
            details: InteractionDetails(type: .call, occurredAt: "2027-01-14T20:00:00.000Z", summary: "Zsummary", body: "Zbody"),
            participants: [.record(id)], followUp: nil, followUpFor: [], addsAttendees: false, unfinishedName: "", isAboutFollowUp: false))
        try link(id, .worksAt, "Example Works", LinkDetails(role: "Steward", startedOn: "2025-01-01", note: "Zlinknote"))
        try link(id, .leads, "Zled")
        return id
    }

    // MARK: What's in a card

    @Test func aCardHasWhatTheSpecSays() throws {
        let people = try test.exports.people([makeEverything()])
        #expect(lines(people) == [
            "BEGIN:VCARD", "VERSION:3.0", "N:Example;Jordan;;;", "FN:Jordan Example", "ORG:Example Works", "TITLE:Steward",
            "EMAIL;TYPE=INTERNET:jordan@example.org", "TEL:555-010-0101", "URL:https://example.org/jordan",
            "ADR:;;1 Example Way\\, Springfield;;;;", "END:VCARD", "",
        ])
    }

    @Test func aPersonWithOnlyANameGetsAShortCard() throws {
        let id = try test.records.create(.person, name: "Sam Example").id
        #expect(lines(try test.exports.people([id])) == ["BEGIN:VCARD", "VERSION:3.0", "N:Example;Sam;;;", "FN:Sam Example", "END:VCARD", ""])
    }

    /// Everything private starts with a Z here, and nothing in the card does.
    @Test func nothingPrivateIsInIt() throws {
        let id = try makeEverything()
        let card = text(try test.exports.people([id]))
        #expect(!card.lowercased().contains("z"))
        for word in ["xe/xem", "opponent", "2027", "2025", "NOTE", "CATEGORIES", "REV", "UID", "Roster", id] {
            #expect(!card.contains(word), "\(word)")
        }
    }

    @Test func notesOnlyIfTicked() throws {
        let people = try test.exports.people([makeEverything()])
        #expect(lines(people, includingNotes: true).filter { $0.hasPrefix("NOTE") } == ["NOTE:Znotes"])
        let card = text(people, includingNotes: true)
        for word in ["ztag", "Zcolumn", "Zvalue", "Zissue", "Zfollowup", "Zsummary", "Zbody", "Zlinknote", "Zled"] {
            #expect(!card.contains(word), "\(word)")
        }
        let quiet = try test.records.create(.person, name: "Sam Example").id
        #expect(!text(try test.exports.people([quiet]), includingNotes: true).contains("NOTE"))
    }

    // MARK: Names

    /// Contacts and phones show a name from its parts, so nothing in it can go missing.
    @Test(arguments: [
        ("Jordan Example", "Example, Jordan", "N:Example;Jordan;;;"),
        ("Dr. Jordan Q. Example", "Example, Jordan", "N:Example;Dr. Jordan Q.;;;"),
        ("Ana de la Cruz", "de la Cruz, Ana", "N:de la Cruz;Ana;;;"),
        ("Placeholder Kim", "Placeholder, Kim", "N:Placeholder;Kim;;;"),
        ("Ana de la Cruz", nil, "N:Cruz;Ana de la;;;"),
        ("Jordan", nil, "N:;Jordan;;;"),
        // The sort name can have the long form, or other capitals.
        ("Rob de la Example", "de la Example, Roberto", "N:de la Example;Rob;;;"),
        ("Ana de la Example", "De La Example, Ana", "N:de la Example;Ana;;;"),
        // As long as the name, or longer.
        ("Sam Example", "Sam Example, Dr.", "N:Example;Sam;;;"),
        ("Sam", "Sam Example, Dr.", "N:;Sam;;;"),
        // Not part of this name, so it's not for anyone else to see.
        ("Jordan Example", "aaa donor", "N:Example;Jordan;;;"),
        ("Jordan Example", "Donor, Big", "N:Example;Jordan;;;"),
        ("Sam; Example, Jr.", nil, "N:Example\\,;Sam\\;;;;Jr."),
        ("Sam Example III 🌻", nil, "N:Example;Sam;;;III 🌻"),
        ("Sam de la Example Jr.", "de la Example, Sam", "N:de la Example;Sam;;;Jr."),
        ("🌻", nil, "N:;🌻;;;"),
        ("Sam 🌻", nil, "N:;Sam 🌻;;;"),
    ] as [(String, String?, String)])
    func theNamePartsAreTheWholeName(name: String, sortName: String?, line: String) {
        #expect(lines([CardWriter.Person(name: name, sortName: sortName)]).first { $0.hasPrefix("N:") } == line)
    }

    /// Contacts drops the rest of a web address after a bare semicolon.
    @Test func aSemicolonInAWebAddressIsEscaped() {
        let card = lines([CardWriter.Person(name: "Sam", website: "https://example.org/a,b;c?d=1")])
        #expect(card.contains("URL:https://example.org/a,b\\;c?d=1"))
    }

    /// Swift takes a semicolon and an accent after it as one character, but to a reader it's still a semicolon.
    @Test func aMarkAfterASemicolonDoesntHideIt() {
        let card = lines([CardWriter.Person(name: "Sam;\u{301} Example", website: "https://example.org/;\u{301}a", org: "A;\u{301}B,\u{FE0F}C\\\u{301}")])
        #expect(card.contains("N:Example;Sam\\;\u{301};;;"))
        #expect(card.contains("URL:https://example.org/\\;\u{301}a"))
        #expect(card.contains("ORG:A\\;\u{301}B\\,\u{FE0F}C\\\\\u{301}"))
    }

    // MARK: The org

    @Test func theOrgIsWorksAtThenMemberOf() throws {
        let both = try test.records.create(.person, name: "Sam Example").id
        try link(both, .memberOf, "A Example Union", LinkDetails(role: "Steward"))
        try link(both, .worksAt, "Example Works", LinkDetails(role: "Cook"))
        let member = try test.records.create(.person, name: "Lee Example").id
        try link(member, .memberOf, "Example Union", LinkDetails(role: "Steward"))
        let neither = try test.records.create(.person, name: "Kim Example").id
        try link(neither, .leads, "Example Council", LinkDetails(role: "Chair"))
        let people = try test.exports.people([both, member, neither])
        #expect(people.map(\.org) == ["Example Works", "Example Union", nil])
        #expect(people.map(\.role) == ["Cook", "Steward", nil])
    }

    /// Two jobs: the one that's first in the person's links.
    @Test func ofTwoItsTheFirstByName() throws {
        let id = try test.records.create(.person, name: "Sam Example").id
        try link(id, .worksAt, "Example Works", LinkDetails(role: "Cook"))
        try link(id, .worksAt, "A Example Cafe")
        let person = try #require(try test.exports.people([id]).first)
        #expect(person.org == "A Example Cafe" && person.role == nil)
    }

    /// The test's clock is at January 15, 2027.
    @Test func aLinkThatEndedIsLeftOut() throws {
        let id = try test.records.create(.person, name: "Sam Example").id
        try link(id, .worksAt, "Example Works", LinkDetails(role: "Cook", isCurrent: false))
        try link(id, .worksAt, "Example Cafe", LinkDetails(role: "Baker", endedOn: "2027-01-14"))
        #expect(try test.exports.people([id]).first?.org == nil)
        try link(id, .memberOf, "Example Union", LinkDetails(endedOn: "2027-01-15"))
        #expect(try test.exports.people([id]).first?.org == "Example Union")
    }

    // MARK: Who

    @Test func onlyPeopleInTheOrderAskedFor() throws {
        let sam = try test.records.create(.person, name: "Sam Example").id
        let org = try test.records.create(.org, name: "Example Works").id
        let ana = try test.records.create(.person, name: "Ana Example").id
        #expect(try test.exports.people([sam, org, ana, "gone"]).map(\.name) == ["Sam Example", "Ana Example"])
        #expect(try test.exports.people([]).isEmpty)
        #expect(lines(try test.exports.people([sam, ana])).filter { $0 == "BEGIN:VCARD" }.count == 2)
    }

    // MARK: Reading it back

    @Test func rostersOwnReaderReadsItBack() throws {
        let person = CardWriter.Person(
            name: "Renée; \"Ren\", Placeholder 🌻", email: "renee@example.org", phone: "+1 (555) 010-0101 ext. 4",
            website: "https://example.org/a,b;c?d=1\\2", address: "1 Example Way, Apt; 2, Springfield, CA 90000",
            org: "Example, Example & Sons; Local 1", role: "Chair, Food; Housing",
            notes: "Line one\nLine two, with; both\\n and C:\\new\n\n" + String(repeating: "Größe 日本語 🌻👩‍👩‍👧 ", count: 30) + "end")
        let record = try #require(try readBack([person], includingNotes: true).first)
        #expect(record.kind == .person && record.name == person.name)
        #expect(record.values[.field(.email)] == person.email)
        #expect(record.values[.field(.phone)] == person.phone)
        #expect(record.values[.field(.website)] == person.website)
        #expect(record.values[.field(.address)] == person.address)
        #expect(record.links.map(\.name) == [person.org] && record.links.map(\.role) == [person.role])
        #expect(record.notes == [person.notes])
    }

    /// Phones are strict about long lines, and a character cut in half would be lost.
    @Test func longLinesAreFoldedBetweenCharacters() throws {
        let person = CardWriter.Person(name: "Sam Example", notes: String(repeating: "日本🌻e\u{301}, ", count: 60))
        let data = CardWriter.file([person], includingNotes: true)
        var line: [UInt8] = [], all: [[UInt8]] = []
        for byte in data { line.append(byte); if byte == 0x0A { all.append(line); line = [] } }
        #expect(line.isEmpty && all.count > 10)
        #expect(all.allSatisfy { $0.count <= 77 && $0.suffix(2) == [0x0D, 0x0A] })
        #expect(all.allSatisfy { String(validating: $0, as: UTF8.self) != nil })
        #expect(try readBack([person], includingNotes: true).first?.notes == [person.notes.trimmingCharacters(in: .whitespaces)])
    }

    /// What Drew typed or imported can't start a line of its own, and so can't add anything to a card.
    @Test(arguments: ["\n", "\r", "\r\n", "\u{2028}", "\u{85}", "\u{0B}"])
    func aLineBreakNeverStartsALine(lineBreak: String) throws {
        let sneaky = "Sam\(lineBreak)NOTE:sneaky\(lineBreak)END:VCARD"
        let person = CardWriter.Person(name: sneaky, sortName: sneaky, email: sneaky, phone: sneaky, website: sneaky, address: sneaky, org: sneaky, role: sneaky)
        let text = text([person])
        #expect(text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("END:VCARD") || $0.hasPrefix("NOTE") }.count == 1)
        #expect(try readBack([person]).count == 1)
    }
}
