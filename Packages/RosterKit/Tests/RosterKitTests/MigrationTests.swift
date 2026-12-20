import Foundation
import GRDB
import Testing
@testable import RosterKit

struct MigrationTests {
    @Test func createsEveryTableInTheSpec() throws {
        let tables = try TestDatabase().strings("""
            SELECT name FROM sqlite_master WHERE type = 'table'
            AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'searchIndex_%' AND name <> 'grdb_migrations'
            """)
        #expect(Set(tables) == [
            "record", "engagementLevel", "linkType", "link", "interaction", "interactionParticipant", "stance",
            "tag", "recordTag", "fieldDefinition", "fieldValue", "wikiLink",
            "searchIndex", "searchEntry", "tableLayout", "draft", "notDuplicate",
        ])
    }

    @Test func seedsBothLadders() throws {
        let database = try TestDatabase()
        func ladder(_ kind: String) throws -> [String] {
            try database.strings("SELECT rank || ' ' || name FROM engagementLevel WHERE kind = '\(kind)' ORDER BY rank")
        }
        #expect(try ladder("person") == ["1 Contact", "2 Supporter", "3 Volunteer", "4 Leader", "5 Core"])
        #expect(try ladder("org") == [
            "-5 Lead adversary", "-4 Opposing coalition", "-3 Adversary", "-2 Unfriendly", "-1 Wary",
            "1 Aware", "2 Friendly", "3 Partner", "4 Coalition member", "5 Core partner",
        ])
        #expect(try database.count("engagementLevel") == 15)
    }

    @Test func seedsEveryLinkType() throws {
        let types = try TestDatabase().strings("""
            SELECT name || ' / ' || inverseName || ' / ' || ifnull(fromKinds, 'any') || ' > ' || ifnull(toKinds, 'any') || iif(symmetric, ' (symmetric)', '')
            FROM linkType WHERE builtIn AND NOT hidden ORDER BY sortOrder
            """)
        #expect(types == [
            "member of / members / person > org",
            "works at / staff / person > org",
            "leads / led by / person > org,campaign",
            "knows / knows / person > person (symmetric)",
            "introduced / introduced by / person > person",
            "coalition partner / coalition partner / org > org (symmetric)",
            "chapter of / chapters / org > org",
            "involved in / involves / person,org > campaign",
            "targets / targeted by / campaign > person,org",
            "attended / attendees / person > event",
            "hosted / hosted by / person,org > event",
            "part of / includes / event > campaign",
            "about / addressed by / campaign,event > issue",
            "represents / represented by / person > place",
            "based in / home to / person,org,event > place",
            "related to / related to / any > any (symmetric)",
        ])
    }

    /// The databases from M1 have no tables at all.
    @Test func openingAnM1DatabaseAddsTheSchemaOnce() throws {
        let directory = try TemporaryDirectory()
        let key = try DatabaseKey(bytes: TestDatabase.key)
        let empty = try DatabasePool(path: directory.databaseURL.path(percentEncoded: false), configuration: .encrypted(with: key))
        try empty.write { try $0.execute(sql: "PRAGMA user_version = 0") }
        try empty.close()

        for _ in 1...2 {
            let database = try AppDatabase(url: directory.databaseURL, key: key)
            let levels = try database.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM engagementLevel") }
            #expect(levels == 15)
            try database.close()
        }
    }

    /// The ones from before log entries had drafts.
    @Test func aV1DatabaseKeepsEverythingAndGetsTheDraftTable() throws {
        let directory = try TemporaryDirectory()
        let key = try DatabaseKey(bytes: TestDatabase.key)
        let old = try DatabasePool(path: directory.databaseURL.path(percentEncoded: false), configuration: .encrypted(with: key))
        try DatabaseMigrator.roster.migrate(old, upTo: "v1_initial")
        try old.write { db in
            #expect(try !db.tableExists("draft"))
            try db.execute(sql: "INSERT INTO record (id, kind, name, createdAt, updatedAt) VALUES ('1', 'person', 'Sample Person', '', '')")
            try db.execute(sql: "INSERT INTO interaction VALUES ('a', 'call', '2026-12-01T00:00:00.000Z', 'Sample call', '', '', '')")
            try db.execute(sql: "INSERT INTO interactionParticipant VALUES ('a', '1')")
        }
        try old.close()

        let database = try AppDatabase(url: directory.databaseURL, key: key)
        #expect(try RecordRepository(database).record(id: "1")?.name == "Sample Person")
        #expect(try InteractionRepository(database).interactions(of: "1").map(\.details.summary) == ["Sample call"])
        #expect(try DraftRepository(database).load() == nil)
        try database.close()
    }

    /// Without one, deleting a record or an issue reads the whole table that points to it.
    @Test func everyForeignKeyHasAnIndex() throws {
        let missing = try TestDatabase().strings("""
            SELECT t.name || '.' || k."from" FROM sqlite_master t, pragma_foreign_key_list(t.name) k
            WHERE t.type = 'table' AND NOT EXISTS (
              SELECT 1 FROM pragma_index_list(t.name) i, pragma_index_info(i.name) c WHERE c.seqno = 0 AND c.name = k."from")
            ORDER BY 1
            """)
        #expect(missing == [])
    }

    @Test func deletedDataIsOverwritten() throws {
        let database = try TestDatabase().database
        #expect(try database.pool.write { try Int.fetchOne($0, sql: "PRAGMA secure_delete") } == 1)
    }
}
