import Testing
@testable import RosterKit

struct LinkTypeRepositoryTests {
    private let test: TestDatabase
    private var links: LinkRepository { test.links }

    init() throws { test = try TestDatabase() }

    private func addMentors() throws -> LinkType {
        try links.addType(name: " mentors ", inverseName: "mentored\nby", isSymmetric: false, fromKinds: [.person], toKinds: [.person])
    }

    private func use(_ type: LinkType, _ details: LinkDetails = LinkDetails()) throws -> String {
        let ids = try (1...2).map { try test.records.create(.person, name: "Sample \($0)").id }
        try links.link([ids[0]], to: .record(ids[1]), as: type.label(isForward: true), details)
        return ids[0]
    }

    @Test func anAddedTypeIsOfferedLast() throws {
        let type = try addMentors()
        #expect(type.name == "mentors" && type.inverseName == "mentored by" && !type.isBuiltIn && !type.isHidden)
        #expect(try links.types().last == type && links.types().count == 17)
        let labels = LinkType.labels(in: try links.types(), from: [.person], to: .person).map(\.text)
        #expect(labels == ["knows", "introduced", "introduced by", "related to", "mentors", "mentored by"])
        #expect(!LinkType.labels(in: try links.types(), from: [.person], to: .org).contains { $0.typeID == type.id })
    }

    @Test func aTypeCanBeForAnyKindOrSeveral() throws {
        let any = try links.addType(name: "funds", inverseName: "funded by", isSymmetric: false, fromKinds: nil, toKinds: [.campaign, .org])
        #expect(any.fromKinds == nil && any.toKinds == [.org, .campaign])
        #expect(try test.strings("SELECT toKinds FROM linkType WHERE id = '\(any.id)'") == ["org,campaign"])
        // All six is the same as any.
        let all = try links.addType(name: "x", inverseName: "y", isSymmetric: false, fromKinds: Set(RecordKind.allCases), toKinds: nil)
        #expect(all.fromKinds == nil)
    }

    @Test func aSymmetricTypeHasOneNameAndOneSetOfKinds() throws {
        let type = try links.addType(name: "neighbor of", inverseName: "ignored", isSymmetric: true, fromKinds: [.person], toKinds: [.org])
        #expect(type.inverseName == "neighbor of" && type.toKinds == [.person])
        try links.renameType(type.id, name: "lives near", inverseName: "ignored")
        #expect(try links.types().last.map { [$0.name, $0.inverseName] } == ["lives near", "lives near"])
    }

    @Test func blankAndTakenNamesAreRefused() throws {
        let type = try addMentors()
        func add(_ name: String, _ inverse: String) throws {
            try links.addType(name: name, inverseName: inverse, isSymmetric: false, fromKinds: nil, toKinds: nil)
        }
        for (name, inverse) in [(" ", "x"), ("x", "\n")] { #expect(throws: LinkError.emptyName) { try add(name, inverse) } }
        for (name, inverse) in [("Mentors", "x"), ("x", "MEMBERS"), ("Member Of", "x"), ("x", "mentors")] {
            #expect(throws: LinkError.nameTaken) { try add(name, inverse) }
        }
        #expect(throws: LinkError.nameTaken) { try links.renameType(type.id, name: "knows", inverseName: "x") }
        #expect(throws: LinkError.emptyName) { try links.renameType(type.id, name: "", inverseName: "x") }
        // Its own names are fine.
        try links.renameType(type.id, name: "Mentors", inverseName: "mentored by")
        #expect(try links.types().count == 17)
    }

    /// Drew can call it anything, and the code still finds it.
    @Test func aRenamedBuiltInTypeIsFoundByItsID() throws {
        try links.renameType(BuiltInLinkType.memberOf.id, name: "belongs to", inverseName: "belongers")
        let type = try #require(try links.types().first { $0.id == BuiltInLinkType.memberOf.id })
        #expect(type.name == "belongs to" && type.inverseName == "belongers" && type.isBuiltIn)
    }

    @Test func hidingKeepsTheLinks() throws {
        let type = try addMentors()
        let person = try use(type)
        try links.setHidden(true, type: type.id)
        #expect(LinkType.labels(in: try links.types(), from: [.person], to: .person).count == 4)
        #expect(try links.links(of: person).map(\.label.text) == ["mentors"])
        try links.setHidden(false, type: type.id)
        #expect(LinkType.labels(in: try links.types(), from: [.person], to: .person).count == 6)
    }

    @Test func onlyAnUnusedTypeOfDrewsOwnCanBeDeleted() throws {
        #expect(throws: LinkError.builtInType) { try links.deleteType(BuiltInLinkType.hosted.id) }
        let type = try addMentors()
        let person = try use(type, LinkDetails(isCurrent: false))
        #expect(throws: LinkError.typeInUse) { try links.deleteType(type.id) }
        try links.remove(try links.links(of: person).map(\.id))
        try links.deleteType(type.id)
        #expect(try links.types().count == 16)
        // Nothing to delete.
        try links.deleteType(type.id)
    }

    @Test func watchingSeesHowManyLinksUseEachType() async throws {
        let type = try addMentors()
        var updates = links.observeTypes().makeAsyncIterator()
        let first = try await updates.next()
        #expect(first?.count == 17 && first?.allSatisfy { $0.count == 0 } == true)
        _ = try use(type, LinkDetails(isCurrent: false))
        #expect(try await updates.next()?.last == LinkTypeUse(type: type, count: 1))
        try links.setHidden(true, type: type.id)
        #expect(try await updates.next()?.last?.type.isHidden == true)
    }
}
