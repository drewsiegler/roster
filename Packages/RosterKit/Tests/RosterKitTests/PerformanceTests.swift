import Foundation
import Testing
@testable import RosterKit

/// `scripts/test.sh` runs these in a release build, because a debug build says nothing about real speed.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ROSTER_PERFORMANCE"] != nil), .serialized)
struct PerformanceTests {
    private static let limit = 100

    @Test func tenThousandRecordsSearchInUnderATenthOfASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        #expect(try test.records.rows(RecordQuery()).count == 10_000)

        for (text, matches) in [("zanzibar", 1), ("sample", 10_000), ("sa", 10_000), ("tanger picnic", nil)] as [(String, Int?)] {
            let (typical, slowest, count) = try time { try test.records.rows(RecordQuery(searchText: text)).count }
            print("SPEED search \"\(text)\": \(count) found, typical \(typical) ms, slowest \(slowest) ms")
            // The typical run, because the slowest one depends on what else the Mac is doing.
            #expect(typical < Self.limit, "search \(text)")
            if let matches { #expect(count == matches) }
        }
        for field in [RecordField.name, .email, .engagement, .tags, .updatedAt] {
            let (typical, slowest, count) = try time { try test.records.rows(RecordQuery(sort: RecordSort(field: field, ascending: false))).count }
            print("SPEED sort all by \(field.rawValue): \(count) rows, typical \(typical) ms, slowest \(slowest) ms")
        }
    }

    /// With 16,000 entries in the log.
    @Test func everyListThatReadsTheLogTakesUnderATenthOfASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        #expect(try test.count("interaction") == 16_000)
        let today = Timestamp.day(from: .now)
        let lists: [(String, RecordQuery)] = [
            ("people with last contact", RecordQuery(kind: .person, needsLastContact: true)),
            ("everything by last contact", RecordQuery(sort: RecordSort(field: .lastContact))),
            ("search with last contact", RecordQuery(kind: .person, searchText: "sample", needsLastContact: true)),
            ("follow-ups", RecordQuery(smartList: .followUps(today: today), needsLastContact: true, sort: RecordSort(field: .followUpOn))),
            ("going cold", RecordQuery(
                smartList: .goingCold(minimumRank: 3, since: Timestamp.startOfDay(90, daysBefore: .now)), sort: RecordSort(field: .lastContact))),
            ("recently touched", RecordQuery(
                smartList: .recent(since: Timestamp.startOfDay(14, daysBefore: .now)), sort: RecordSort(field: .touchedAt, ascending: false))),
        ]
        for (name, query) in lists {
            let (typical, slowest, count) = try time { try test.records.rows(query).count }
            print("SPEED \(name): \(count) rows, typical \(typical) ms, slowest \(slowest) ms")
            #expect(typical < Self.limit && count > 10, "\(name)")
        }
    }

    /// With one column of each type, filled in for 8,000 people and orgs.
    @Test func drewsColumnsTakeUnderATenthOfASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        try SampleData.addColumns(to: test.database)
        let fields = try test.fields.fields().filter { $0.kind == .person }
        #expect(fields.count == 8)
        func check(_ name: String, _ query: RecordQuery) throws {
            let (typical, slowest, count) = try time { try test.records.rows(query).count }
            print("SPEED \(name): \(count) rows, typical \(typical) ms, slowest \(slowest) ms")
            #expect(typical < Self.limit && count > 10, "\(name)")
        }
        try check("people with 8 columns", RecordQuery(kind: .person, needsLastContact: true))
        for field in fields {
            try check("people by \(field.type)", RecordQuery(kind: .person, sort: RecordSort(column: .custom(field.id), ascending: false)))
        }
        let places = fields.filter(\.type.hasChoices)
        try check("people filtered by 2 columns", RecordQuery(
            kind: .person, fieldFilters: places.map { .isAny($0.id, of: Set($0.choices.prefix(2).map(\.id))) }, needsLastContact: true))
        try check("people with a blank", RecordQuery(kind: .person, fieldFilters: [.isBlank(places[0].id)]))
        for count in [1, 3, 8] {
            let ids = fields.prefix(count).map(\.id)
            let (typical, slowest, _) = try time { try test.fields.values(of: ids).count }
            print("SPEED fill in \(count) columns: typical \(typical) ms, slowest \(slowest) ms")
            #expect(typical < Self.limit)
        }
        let start = ContinuousClock.now
        try test.fields.delete(#require(fields.first { $0.type == .text }).id)
        print("SPEED delete a text column: \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms")
    }

    @Test func findingANameIsQuickerThanTyping() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        let (build, _, _) = try time { try test.records.nameIndex(includingArchived: true).matches("sample", limit: 50).count }
        print("SPEED read every name: typical \(build) ms")
        #expect(build < Self.limit)
        let index = try test.records.nameIndex(includingArchived: true)
        for text in ["s", "sample", "sample person 42", "smplprsn", "zzz"] {
            let (typical, slowest, count) = try time { index.matches(text, limit: 50).count }
            print("SPEED find \"\(text)\": \(count) shown, typical \(typical) ms, slowest \(slowest) ms")
            #expect(typical < 16)
        }
    }

    @Test func linkingAThousandRecordsTakesUnderHalfASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        #expect(try test.count("link") > 7_000)
        let people = try test.records.rows(RecordQuery(kind: .person)).map(\.id)
        let member = try #require(LinkType.labels(in: test.links.types(), from: [.person], to: .org).first)
        let start = ContinuousClock.now
        let change = try test.links.link(Array(people.prefix(1_000)), to: .new(.org, name: "Sample Org"), as: member)
        let took = Int((ContinuousClock.now - start) / .milliseconds(1))
        print("SPEED link 1,000 to one org: \(took) ms")
        #expect(took < 500 && change.recordIDs.count == 1_001)
        let org = try #require(test.strings("SELECT id FROM record WHERE name = 'Sample Org'").first)
        let (typical, slowest, count) = try time { try test.links.links(of: org).count }
        print("SPEED read \(count) links: typical \(typical) ms, slowest \(slowest) ms")
        #expect(typical < Self.limit && count == 1_000)
    }

    /// Roster can't do anything else while it deletes, and that includes locking itself.
    @Test func deletingAThousandRecordsForeverTakesUnderASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        let ids = try test.records.rows(RecordQuery()).prefix(1_000).map(\.id)
        try test.records.archive(ids)
        for count in [1, 999] {
            let start = ContinuousClock.now
            try test.records.deleteForever(Array(count == 1 ? ids.prefix(1) : ids.suffix(999)))
            let took = Int((ContinuousClock.now - start) / .milliseconds(1))
            print("SPEED delete \(count) forever: \(took) ms")
            #expect(took < 1_000)
        }
        #expect(try test.records.rows(RecordQuery()).count == 9_000)
    }

    /// Roster backs up and checks the backup while it locks, with the records still on screen.
    @Test @MainActor func lockingWithTenThousandRecordsTakesUnderASecond() async throws {
        let directory = try TemporaryDirectory()
        let session = VaultSession(databaseURL: directory.url.appending(path: "Vault/roster.sqlite"), keyStore: InMemoryKeyStore())
        try session.beginOnboarding()
        try session.finishOnboarding(confirmation: #require(session.pendingRecoveryKey).groups.suffix(2).joined())
        try SampleData.generate(count: 10_000, into: #require(session.database))
        for round in 1...3 {
            let start = ContinuousClock.now
            session.lock()
            let took = Int((ContinuousClock.now - start) / .milliseconds(1))
            print("SPEED lock and back up, round \(round): \(took) ms")
            #expect(took < 1_000)
            #expect(session.lastBackupFailure == nil)
            try await session.unlock(reason: "test")
            _ = try RecordRepository(#require(session.database)).create(.person, name: "Sample")
        }
    }

    /// With 100,000 stances of 8,000 people and orgs.
    @Test func stancesTakeUnderATenthOfASecond() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        try SampleData.addStances(to: test.database)
        #expect(try test.count("stance") > 95_000)
        let issues = try test.stances.issues().prefix(3).map(\.id)
        func check(_ name: String, _ work: () throws -> Int) throws {
            let (typical, slowest, count) = try time(work)
            print("SPEED \(name): \(count) rows, typical \(typical) ms, slowest \(slowest) ms")
            #expect(typical < Self.limit && count > 10, "\(name)")
        }
        try check("stances on one issue") { try test.stances.current(on: issues[0]).count }
        try check("people by stance") { try test.records.rows(RecordQuery(kind: .person, sort: RecordSort(column: .stance(issues[0]), ascending: false))).count }
        try check("people filtered by stance") {
            try test.records.rows(RecordQuery(kind: .person, stanceFilters: [StanceFilter(issueID: issues[0], levels: [.ally, .activeAlly])])).count
        }
        let today = Timestamp.day(from: .now)
        try check("a spectrum") { try test.records.rows(RecordQuery(smartList: .spectrum(issueID: issues[0], today: today))).count }
    }

    /// 10,000 people from a few hundred names, so many share a last name, and 1 in 20 is someone else again.
    @Test func findingDuplicatesAmongTenThousandPeopleTakesUnderATenthOfASecond() throws {
        let test = try TestDatabase()
        let firsts = (0..<120).map { "Sample\($0)" } + ["Jo", "Jordan", "J.", "Ann", "Anna"], lasts = (0..<80).map { "Example\($0)" }
        var random = SystemRandomNumberGenerator()
        try test.database.pool.write { db in
            let insert = try db.cachedStatement(sql: """
                INSERT INTO record (id, kind, name, email, phone, notes, createdAt, updatedAt) VALUES (?, 'person', ?, ?, ?, ?, '', '')
                """)
            for index in 0..<10_000 {
                let again = index % 20 == 0 ? index / 2 : index
                let name = index % 7 == 0 ? "\(lasts[index % 80]), \(firsts[index % 125])" : "\(firsts.randomElement(using: &random)!) \(lasts[again % 80])"
                let notes = index % 50 == 0 ? "Other contact info\nEmail: person\(again + 1)@example.org" : ""
                try insert.execute(arguments: [UUID().uuidString, name, "person\(again)@example.org", String(format: "555-%07d", again), notes])
            }
        }
        let (typical, slowest, count) = try time { try test.merges.duplicates(of: .person).count }
        print("SPEED find duplicates: \(count) groups, typical \(typical) ms, slowest \(slowest) ms")
        #expect(typical < Self.limit && count > 500)
    }

    /// The sample's 10,000 records with their links, log, stances and columns.
    @Test func exportingEverythingTakesUnderTwoSeconds() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        let (typical, slowest, size) = try time { try test.exports.everything().count }
        print("SPEED export everything as JSON: \(size / 1_000_000) MB, typical \(typical) ms, slowest \(slowest) ms")
        #expect(typical < 2_000)
    }

    /// The list Drew sees as CSV: 10,000 rows of 8 cells, some with quotes, commas and line breaks in them.
    @Test func writingTenThousandRowsTakesUnderAQuarterOfASecond() throws {
        let row = ["Sample Person", "sample@example.org", "+1 555-010-0100", "Sample Union, Local 5", "line one\nline two", "=not a formula", "2026-01-02", "José"]
        let rows = Array(repeating: row, count: 10_000)
        let (typical, slowest, size) = try time { DelimitedText.csv(rows).count }
        print("SPEED write 10,000 rows: \(size / 1_000) KB, typical \(typical) ms, slowest \(slowest) ms")
        #expect(typical < 250)
    }

    /// Finding them happens once as the Link Note sheet opens, and matching on every key.
    @Test func aVaultWithTenThousandNotesIsQuickToSearch() throws {
        let wiki = try TestWiki((0..<10_000).map { "Folder \($0 % 100)/Sample Note \($0) Rent.md" })
        let (reading, slowestReading, found) = try time { try WikiFolder.find(in: wiki.url) }
        let (indexing, _, index) = try time { WikiNoteIndex(found) }
        let (matching, slowestMatch, matches) = try time { index.matches("note rent 99") }
        print("SPEED 10,000 notes: finding \(reading) ms (slowest \(slowestReading)), indexing \(indexing) ms, matching \(matching) ms (slowest \(slowestMatch))")
        #expect(found.count == 10_000 && !matches.isEmpty)
        #expect(reading + indexing < 1_000 && matching < 50)
    }

    /// 50,000 rows of 8 cells, some with quotes, commas and line breaks in them.
    @Test func readingFiftyThousandRowsTakesUnderASecond() throws {
        let row = "Sample Person,sample@example.org,555-010-0100,\"Sample Union, Local 5\",\"line one\nline two\",Tenant list,2026-01-02,José"
        let data = Data(Array(repeating: row, count: 50_000).joined(separator: "\r\n").utf8)
        let (typical, slowest, count) = try time { try DelimitedText.rows(in: data).count }
        print("SPEED read 50,000 rows: typical \(typical) ms, slowest \(slowest) ms")
        #expect(count == 50_000)
        #expect(typical < 1_000)
    }

    /// 5,000 cards as Contacts writes them, one in ten with a photo of about 100 KB.
    @Test func readingFiveThousandCardsTakesUnderASecond() throws {
        let photo = Array(repeating: String(repeating: "QUJD", count: 18), count: 1_400).joined(separator: "\r\n ")
        let text = (1...5_000).map { number in
            "BEGIN:VCARD\r\nVERSION:3.0\r\nN:Person \(number);Sample;;;\r\nFN:Sample Person \(number)\r\nORG:Org \(number % 50);\r\nTITLE:Organizer\r\n"
                + "item1.EMAIL;type=INTERNET;type=pref:sample\(number)@example.org\r\nTEL;type=CELL;type=VOICE;type=pref:555-010-\(number % 100)\r\n"
                + "item2.ADR;type=HOME:;;\(number) Sample St;Springfield;CA;95000;USA\r\nNOTE:Met at the rent meeting\\, spring.\\nCares about repairs.\r\n"
                + "CATEGORIES:housing,volunteers\r\n" + (number.isMultiple(of: 10) ? "PHOTO;ENCODING=b;TYPE=JPEG:\(photo)\r\n" : "") + "END:VCARD\r\n"
        }.joined()
        let data = Data(text.utf8)
        let label = LinkLabel(typeID: BuiltInLinkType.worksAt.id, isForward: true, text: "works at")
        let (typical, slowest, count) = try time { try ContactCards.records(in: [data], orgLabel: label).records.count }
        print("SPEED read 5,000 cards (\(data.count / 1_048_576) MB): typical \(typical) ms, slowest \(slowest) ms")
        #expect(count == 5_000)
        #expect(typical < 1_000)
    }

    /// 5,000 rows with an org, tags, a level and notes, into a database with 10,000 records.
    @Test func importingFiveThousandRowsTakesUnderThreeSeconds() throws {
        let test = try TestDatabase()
        try SampleData.generate(count: 10_000, into: test.database)
        let headings = ["Name", "Email", "Organization", "Tags", "Engagement", "Notes", "Shift"]
        let rows = (1...5_000).map { ["Imported Person \($0)", "imported\($0)@example.org", "Org \($0 % 50)", "housing, list", "Volunteer", "Note \($0)", $0.isMultiple(of: 2) ? "Day" : "Night"] }
        let start = ContinuousClock.now
        let columns = ImportColumns(kind: .person, headings: headings, targets: try test.imports.guess(headings, rows: rows, for: .person))
        let preview = try test.imports.preview(columns.records(from: rows), newColumns: columns.newColumns)
        let previewed = ContinuousClock.now
        let undo = try test.imports.run(preview)
        let imported = ContinuousClock.now
        _ = try undo.applied(to: test.database)
        let undone = ContinuousClock.now
        func ms(_ duration: Duration) -> Int { Int(duration / .milliseconds(1)) }
        print("SPEED import 5,000 rows: preview \(ms(previewed - start)) ms, import \(ms(imported - previewed)) ms, undo \(ms(undone - imported)) ms")
        #expect(preview.toCreate == 5_000 && preview.unfitting == 0)
        #expect(imported - start < .seconds(3))
        #expect(undone - imported < .seconds(3))
        #expect(try test.count("record") == 10_000)
    }

    private func time<Result>(_ work: () throws -> Result) throws -> (typical: Int, slowest: Int, result: Result) {
        var times: [Duration] = []
        var result: Result?
        for _ in 0..<20 {
            let start = ContinuousClock.now
            result = try work()
            times.append(ContinuousClock.now - start)
        }
        times.sort()
        return (Int(times[10] / .milliseconds(1)), Int(times[19] / .milliseconds(1)), result!)
    }
}
