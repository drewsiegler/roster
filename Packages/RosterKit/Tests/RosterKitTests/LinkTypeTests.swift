import Testing
@testable import RosterKit

struct LinkTypeTests {
    private let test: TestDatabase
    private let types: [LinkType]

    init() throws {
        test = try TestDatabase()
        types = try test.links.types()
    }

    private func labels(_ from: Set<RecordKind>, _ to: RecordKind) -> [String] {
        LinkType.labels(in: types, from: from, to: to).map(\.text)
    }

    @Test func labelsReadCorrectlyFromEachSide() {
        #expect(labels([.person], .org) == ["member of", "works at", "leads", "related to"])
        #expect(labels([.org], .person) == ["members", "staff", "led by", "related to"])
        #expect(labels([.event], .person) == ["attendees", "hosted by", "related to"])
    }

    /// "knows" is the same both ways, and "introduced" isn't.
    @Test func sameKindsOfferBothDirectionsOnce() {
        #expect(labels([.person], .person) == ["knows", "introduced", "introduced by", "related to"])
        #expect(labels([.org], .org) == ["coalition partner", "chapter of", "chapters", "related to"])
    }

    @Test func mixedRecordsGetOnlyWhatFitsThemAll() {
        #expect(labels([.person, .org], .campaign) == ["involved in", "targeted by", "related to"])
        #expect(labels([.person, .issue], .org) == ["related to"])
    }

    @Test func hiddenTypesAreNotOffered() throws {
        try test.execute("UPDATE linkType SET hidden = 1 WHERE id IN (?, ?)", [BuiltInLinkType.memberOf.id, BuiltInLinkType.relatedTo.id])
        let types = try test.links.types()
        #expect(LinkType.labels(in: types, from: [.person], to: .org).map(\.text) == ["works at", "leads"])
        #expect(LinkType.labels(in: types, from: [.issue], to: .place).isEmpty)
    }
}
