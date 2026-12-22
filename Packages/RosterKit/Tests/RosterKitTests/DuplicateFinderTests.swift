import Foundation
import GRDB
import Testing
@testable import RosterKit

struct DuplicateFinderTests {
    private let test: TestDatabase

    init() throws { test = try TestDatabase() }

    @discardableResult
    private func add(_ name: String, _ kind: RecordKind = .person, email: String? = nil, phone: String? = nil, notes: String? = nil) throws -> String {
        let id = try test.records.create(kind, name: name).id
        if let email { try test.records.setText(email, of: .email, for: [id]) }
        if let phone { try test.records.setText(phone, of: .phone, for: [id]) }
        if let notes { try test.records.setNotes(notes, for: id) }
        return id
    }

    private func groups(_ kind: RecordKind = .person) throws -> [Set<String>] { try test.merges.duplicates(of: kind).map { Set($0.ids) } }
    private func reasons(_ kind: RecordKind = .person) throws -> [DuplicateGroup.Reason] { try test.merges.duplicates(of: kind).map(\.reason) }

    @Test(arguments: ["Lee, Jordan", "JORDAN LEE", "Jordán Lee", "Jordan  Lee.", "jordan lee"])
    func theSameName(_ other: String) throws {
        let (a, b) = (try add("Jordan Lee"), try add(other))
        #expect(try groups() == [[a, b]])
        #expect(try reasons() == [.name])
    }

    @Test(arguments: [("J.R. Lee", "JR Lee"), ("Ann O’Lee", "Ann OLee"), ("Ann O'Lee", "ann o’lee")])
    func punctuationInsideAWordDoesntSplitIt(_ first: String, _ second: String) throws {
        let (a, b) = (try add(first), try add(second))
        #expect(try groups() == [[a, b]])
        #expect(try reasons() == [.name])
    }

    @Test(arguments: ["J. Lee", "Jo Lee", "Jordan M. Lee", "J Lee"])
    func aSimilarName(_ other: String) throws {
        let (a, b) = (try add("Jordan Lee"), try add(other))
        #expect(try groups() == [[a, b]])
        #expect(try reasons() == [.similarName])
    }

    @Test(arguments: [("Jordan Lee", "Jordan Leeds"), ("Ann Lee", "Jordan Lee"), ("Jordan Lee", "Lee Jordan"), ("Jordan", "Jordan Lee"), ("Joanna Lee", "Jordan Lee"), ("Lee", "L. Lee")])
    func namesThatArentAlike(_ first: String, _ second: String) throws {
        try add(first)
        try add(second)
        #expect(try groups() == [])
    }

    @Test func theSameEmailOrPhone() throws {
        let (a, b) = (try add("Ada", email: "A@Example.org"), try add("Ben", email: "a@example.org"))
        let (c, d) = (try add("Cleo", phone: "+1 (555) 010-0199"), try add("Dov", phone: "555.010.0199"))
        try add("Esi", phone: "010-99")
        try add("Flo", phone: "01099")
        try add("Gus")
        try add("Hal")
        #expect(try groups() == [[a, b], [c, d]])
        #expect(try reasons() == [.email, .phone])
    }

    /// By last name, as the list sorts people.
    @Test func aGroupIsInNameOrder() throws {
        let jordan = try add("Jordan Zee", email: "x@example.org"), ann = try add("Ann Ames", email: "x@example.org")
        let bo = try add("Bo Lee", email: "X@example.org")
        #expect(try test.merges.duplicates(of: .person).map(\.ids) == [[ann, bo, jordan]])
        #expect(try test.merges.duplicates(of: .person).map(\.names) == [["Ann Ames", "Bo Lee", "Jordan Zee"]])
    }

    /// An office's main line or a family's email isn't a sign that people are the same, and the group would be too big to merge.
    @Test func aPhoneOrEmailSharedByMoreThanTenDoesntCount() throws {
        let staff = try (0..<11).map { try add("Sample Staff \($0)", email: "info@example.org", phone: "555-010-0100") }
        let (a, b) = (try add("Ann Roe", phone: "555-010-0199"), try add("A. Roe Example", phone: "5550100199"))
        #expect(try groups() == [[a, b]])
        try test.records.archive([staff[0]])
        #expect(try groups() == [Set(staff.dropFirst()), [a, b]])
    }

    /// After two have been merged, a third source still matches what's in the notes.
    @Test func whatsInTheNotesCountsToo() throws {
        let a = try add("Ada", email: "ada@example.org", notes: "Met at the library.\n\nOther contact info\nEmail: a.l@example.org\nPhone: 555-010-0199")
        let (b, c) = (try add("A. Lovelace", email: "a.l@example.org"), try add("Countess", phone: "5550100199"))
        #expect(try groups() == [[a, b, c]])
    }

    @Test func aGroupIsListedOnceUnderItsSurestReason() throws {
        let (a, b) = (try add("Jordan Lee", phone: "555-010-0199"), try add("Jordan Lee", email: "j@example.org"))
        let c = try add("J. Lee", email: "J@example.org")
        let (d, e) = (try add("Sam Roe"), try add("Sam Roe"))
        #expect(try groups() == [[a, b, c], [d, e]])
        #expect(try reasons() == [.email, .name])
    }

    /// Or Jo Lee would put Jordan and Joanna in one group.
    @Test func similarNamesComeTwoAtATime() throws {
        let (jo, jordan, joanna) = (try add("Jo Lee"), try add("Jordan Lee"), try add("Joanna Lee"))
        #expect(Set(try groups()) == [[jo, jordan], [jo, joanna]])
        #expect(try reasons() == [.similarName, .similarName])
    }

    @Test func orgsHaveTheirOwnAndArentSimilarByTheirLastWord() throws {
        let (a, b) = (try add("Example Union", .org), try add("EXAMPLE UNION", .org))
        try add("Example Tenants Union", .org)
        try add("Ex Tenants Union", .org)
        try add("Example Union", .person)
        #expect(try groups(.org) == [[a, b]])
        #expect(try groups(.person) == [])
    }

    @Test func theArchiveIsLeftOut() throws {
        let a = try add("Jordan Lee")
        try add("Jordan Lee")
        try test.records.archive([a])
        #expect(try groups() == [])
    }

    @Test func notTheSameIsRemembered() throws {
        let (a, b, c) = (try add("Jordan Lee"), try add("Jordan Lee"), try add("Jordan Lee"))
        let (d, e) = (try add("Sam Roe"), try add("Sam Roe"))
        let (jo, jordan) = (try add("Jo Kay"), try add("Jordan M. Kay"))
        try test.merges.keepApart([jo, jordan])
        try test.merges.keepApart([a, b, c])
        #expect(try groups() == [[d, e]])
        #expect(try test.count("notDuplicate") == 4)
        #expect(try MergeRepository(test.database).duplicates(of: .person).map { Set($0.ids) } == [[d, e]])
        // Another one is new, so it's asked about, one at a time: those three never come up together.
        let f = try add("Jordan Lee")
        #expect(try groups() == [[a, f], [d, e]])
        try test.merges.keepApart([a, f])
        #expect(try groups() == [[b, f], [d, e]])
        try test.merges.keepApart([b, f])
        try test.merges.keepApart([c, f])
        #expect(try groups() == [[d, e]])
        try test.records.archive([a])
        try test.records.deleteForever([a])
        #expect(try test.count("notDuplicate") == 4)
    }

    /// Whatever they have in common with someone in between.
    @Test func twoKeptApartAreNeverInOneGroup() throws {
        let (father, son) = (try add("Jordan Lee", email: "lee@example.org"), try add("Jordan Lee", phone: "555-010-0199"))
        try test.merges.keepApart([father, son])
        _ = try add("J. Lee", email: "lee@example.org", phone: "555-010-0199")
        let found = try groups()
        #expect(found.count == 1 && !found.contains { $0.contains(father) && $0.contains(son) })
        for _ in 1...5 { #expect(try groups() == found) }
    }

    /// The one that's like both of them can be the oldest.
    @Test func twoKeptApartAreNeverInTheGroupOfAnOlderOne() throws {
        let (oldest, father, son) = (try add("Jordan Lee"), try add("Jordan Lee"), try add("Jordan Lee"))
        try test.merges.keepApart([father, son])
        #expect(try groups() == [[oldest, father]])
    }

    /// Or the list would change from one time to the next.
    @Test func whoeverWasMadeFirstIsOfferedFirst() throws {
        let one = try add("Ann Poe", email: "ann@example.org"), other = try add("Sam Roe", email: "sam@example.org")
        try test.merges.keepApart([one, other])
        let both = try add("Kim Doe", email: "ann@example.org")
        try test.records.setNotes("Other contact info\nEmail: sam@example.org", for: both)
        for _ in 1...5 { #expect(try groups() == [[one, both]]) }
    }

    @Test func notTheSameCanBeUndone() throws {
        let (a, b) = (try add("Jordan Lee"), try add("Jordan Lee"))
        let undo = try test.merges.keepApart([a, b])
        #expect(try groups().isEmpty && undo.recordIDs.isEmpty)
        let redo = try undo.applied(to: test.database)
        #expect(try groups() == [[a, b]])
        _ = try redo.applied(to: test.database)
        #expect(try groups().isEmpty)
        #expect(try test.merges.keepApart([b, a]).isEmpty)
    }

    @Test func aV2DatabaseKeepsEverythingAndGetsTheNewTable() throws {
        let directory = try TemporaryDirectory()
        let key = try DatabaseKey(bytes: TestDatabase.key)
        let old = try DatabasePool(path: directory.databaseURL.path(percentEncoded: false), configuration: .encrypted(with: key))
        try DatabaseMigrator.roster.migrate(old, upTo: "v2_draft")
        try old.write { db in
            #expect(try !db.tableExists("notDuplicate"))
            try db.execute(sql: "INSERT INTO record (id, kind, name, createdAt, updatedAt) VALUES ('1', 'person', 'Sample Person', '', '')")
            try db.execute(sql: "INSERT INTO record (id, kind, name, createdAt, updatedAt) VALUES ('2', 'person', 'Sample Person', '', '')")
        }
        try old.close()
        let database = try AppDatabase(url: directory.databaseURL, key: key)
        #expect(try MergeRepository(database).duplicates(of: .person).map(\.ids) == [["1", "2"]])
        try MergeRepository(database).keepApart(["2", "1"])
        #expect(try MergeRepository(database).duplicates(of: .person).isEmpty)
        try database.close()
    }
}
