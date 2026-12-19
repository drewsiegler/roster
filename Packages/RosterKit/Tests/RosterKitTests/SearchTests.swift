import Foundation
import Testing
@testable import RosterKit

struct SearchTests {
    private let test: TestDatabase
    private let jordan: Record
    private let tenants: Record

    init() throws {
        test = try TestDatabase()
        jordan = try test.records.create(.person, name: "Jordan Sample")
        try test.records.setText("Sample, Jordan", of: .sortName, for: [jordan.id])
        try test.records.setText("jordan.sample@example.org", of: .email, for: [jordan.id])
        try test.records.setNotes("Brings tangerines to meetings. Knows O'Brien and José.", for: jordan.id)
        tenants = try test.records.create(.org, name: "Tenants of Example Street")
    }

    private func search(_ text: String) throws -> [String] {
        try test.records.rows(RecordQuery(searchText: text)).map(\.name)
    }

    @Test func findsAWordInsideANote() throws {
        #expect(try search("tangerines") == ["Jordan Sample"])
        #expect(try search("bananas") == [])
    }

    @Test func findsCustomFieldsOfTextTypes() throws {
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'org', 'About', 'longText'), ('f2', 'org', 'Size', 'number')")
        try test.execute("INSERT INTO fieldValue VALUES (?, 'f1', 'rent strike veterans'), (?, 'f2', '4711')", [tenants.id, tenants.id])
        #expect(try search("veterans") == ["Tenants of Example Street"])
        #expect(try search("4711") == [])
    }

    @Test func findsEveryoneInAnInteraction() throws {
        try test.addInteraction("Planned the picnic", body: "Needs a permit", with: [jordan.id, tenants.id])
        #expect(try search("picnic") == ["Jordan Sample", "Tenants of Example Street"])
        #expect(try search("permit").count == 2)
    }

    @Test func findsWordsByTheirStartIgnoringCaseAndAccents() throws {
        #expect(try search("ten") == ["Tenants of Example Street"])
        #expect(try search("TANG") == ["Jordan Sample"])
        #expect(try search("jose") == ["Jordan Sample"])
        #expect(try search("jösé") == ["Jordan Sample"])
        #expect(try search("enants") == [])
    }

    @Test func everyWordMustMatch() throws {
        #expect(try search("jordan tangerines") == ["Jordan Sample"])
        #expect(try search("jordan bananas") == [])
    }

    @Test(arguments: ["O'Brien", "jordan.sample@example.org", "\"tangerines", "(tangerines)", "tangerines*", "tangerines -"])
    func oddSearchTextStillFinds(text: String) throws {
        #expect(try search(text) == ["Jordan Sample"])
    }

    @Test(arguments: ["", "   ", "\"", "(", "*", "-", "^:"])
    func textWithNothingToMatchShowsEverything(text: String) throws {
        #expect(try search(text).count == 2)
    }

    @Test(arguments: ["NOT", "tangerines OR", "NEAR(a b)", "name:", "李", "\u{0}"])
    func searchOperatorsAreJustWords(text: String) throws {
        _ = try search(text)
    }

    @Test func editsAndDeletesUpdateTheIndex() throws {
        try test.records.setNotes("Now brings plums", for: jordan.id)
        #expect(try search("tangerines") == [])
        #expect(try search("plums") == ["Jordan Sample"])
        try test.records.archive([jordan.id])
        try test.records.deleteForever([jordan.id])
        #expect(try test.strings("SELECT rowid FROM searchIndex WHERE searchIndex MATCH 'plums'") == [])
        #expect(try test.count("searchEntry") == 1)
    }

    /// Looks at the index's own storage, because a deleted word can still be there when no search finds it.
    private func indexHolds(_ word: String) throws -> Bool {
        // A word is stored without the letters it shares with the one before it, so this looks for how it ends.
        try !test.strings("SELECT id FROM searchIndex_data WHERE instr(block, CAST('\(word.dropFirst(3))' AS BLOB))").isEmpty
    }

    @Test func wordsDeletedForeverLeaveTheIndex() throws {
        try SampleData.generate(count: 200, into: test.database)
        let ids = try test.records.rows(RecordQuery()).map(\.id).filter { $0 != tenants.id }
        try test.records.setNotes("xylophonist", for: jordan.id)
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'person', 'Skill', 'text')")
        try test.execute("INSERT INTO fieldValue VALUES (?, 'f1', 'quizmaster')", [jordan.id])
        try test.addInteraction("Talked about zeppelins", with: [jordan.id])
        for word in ["xylophonist", "quizmaster", "zeppelins", "tangerines"] { #expect(try indexHolds(word), "\(word)") }
        try test.records.archive(ids)
        try test.records.deleteForever(ids)
        for word in ["xylophonist", "quizmaster", "zeppelins", "tangerines"] { #expect(try !indexHolds(word), "\(word)") }
        #expect(try search("tenants") == ["Tenants of Example Street"])

        // Edits still take words out right away.
        try test.records.setNotes("xylophonist", for: tenants.id)
        #expect(try indexHolds("xylophonist"))
        try test.records.setNotes("", for: tenants.id)
        #expect(try !indexHolds("xylophonist"))
    }

    @Test func aFailedDeletionChangesNothing() throws {
        try test.records.setNotes("xylophonist", for: jordan.id)
        try test.records.archive([jordan.id])
        try test.execute("CREATE TEMP TRIGGER fails BEFORE DELETE ON record BEGIN SELECT RAISE(ABORT, 'no'); END")
        #expect(throws: (any Error).self) { try test.records.deleteForever([jordan.id]) }
        #expect(try test.strings("SELECT rowid FROM searchIndex WHERE searchIndex MATCH 'xylophonist'").count == 1)
        // Edits still take words out right away.
        try test.records.setNotes("", for: jordan.id)
        #expect(try !indexHolds("xylophonist"))
    }

    /// SQLite skips the delete triggers when a row is replaced, unless it's told not to.
    @Test func aReplacedValueLeavesTheIndex() throws {
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'person', 'Skill', 'text')")
        for skill in ["juggling", "origami"] {
            try test.execute("INSERT OR REPLACE INTO fieldValue VALUES (?, 'f1', ?)", [jordan.id, skill])
        }
        #expect(try search("origami") == ["Jordan Sample"])
        #expect(try !indexHolds("juggling"))
        #expect(try test.count("searchIndex") == test.count("searchEntry"))
    }

    /// Foreign keys delete these rows, so their own triggers have to clean up.
    @Test func deletingARecordRemovesItsCustomFieldsFromTheIndex() throws {
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'person', 'Skill', 'text')")
        try test.execute("INSERT INTO fieldValue VALUES (?, 'f1', 'juggling')", [jordan.id])
        try test.addInteraction("Only theirs: origami", with: [jordan.id])
        #expect(try test.count("searchEntry") == 4)
        try test.records.archive([jordan.id])
        try test.records.deleteForever([jordan.id])
        #expect(try test.count("searchEntry") == 1)
        #expect(try test.strings("SELECT rowid FROM searchIndex WHERE searchIndex MATCH 'juggling OR origami'") == [])
    }

    @Test func rebuildingFindsTheSameThings() throws {
        try test.execute("INSERT INTO fieldDefinition (id, kind, name, type) VALUES ('f1', 'person', 'Skill', 'text')")
        try test.execute("INSERT INTO fieldValue VALUES (?, 'f1', 'juggling')", [jordan.id])
        try test.addInteraction("Planned the picnic", with: [tenants.id])
        try test.execute("DELETE FROM searchIndex")
        #expect(try search("tangerines") == [])
        try test.database.rebuildSearchIndex()
        #expect(try search("tangerines") == ["Jordan Sample"])
        #expect(try search("juggling") == ["Jordan Sample"])
        #expect(try search("picnic") == ["Tenants of Example Street"])
        try test.records.setNotes("Edited after rebuilding", for: jordan.id)
        #expect(try search("rebuilding") == ["Jordan Sample"])
    }
}
