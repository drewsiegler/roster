import Foundation
import Testing
@testable import RosterKit

struct ImportTests {
    private let test: TestDatabase
    private static let member = LinkLabel(typeID: BuiltInLinkType.memberOf.id, isForward: true, text: "member of")
    private static let works = LinkLabel(typeID: BuiltInLinkType.worksAt.id, isForward: true, text: "works at")

    init() throws { test = try TestDatabase() }

    private func columns(_ csv: String, _ kind: RecordKind = .person, _ targets: [ImportTarget]? = nil) throws -> (ImportColumns, [[String]]) {
        let rows = try DelimitedText.rows(in: Data(csv.utf8))
        let body = Array(rows.dropFirst())
        return (ImportColumns(kind: kind, headings: rows[0], targets: try targets ?? test.imports.guess(rows[0], rows: body, for: kind)), body)
    }

    private func preview(_ csv: String, _ kind: RecordKind = .person, _ targets: [ImportTarget]? = nil) throws -> ImportPreview {
        let (columns, body) = try columns(csv, kind, targets)
        return try test.imports.preview(columns.records(from: body), newColumns: columns.newColumns)
    }

    @discardableResult
    private func importing(_ csv: String, _ kind: RecordKind = .person, _ targets: [ImportTarget]? = nil, tag: String? = nil) throws -> RowsChange {
        try test.imports.run(preview(csv, kind, targets), tag: tag)
    }

    private func person(_ name: String) throws -> Record {
        let id = try #require(test.strings("SELECT id FROM record WHERE name = '\(name)'").first)
        return try #require(try test.records.record(id: id))
    }

    /// Every table but the search index, which `rebuild` numbers again.
    private func tables() throws -> [String: [String]] { try test.database.everything().filter { !$0.key.hasPrefix("search") } }

    // MARK: Guessing

    @Test(arguments: [
        // Google Contacts
        ("Name", ImportTarget.field(.name)), ("Given Name", .firstName), ("Family Name", .lastName), ("E-mail 1 - Value", .field(.email)),
        ("Phone 1 - Value", .field(.phone)), ("Phone 1 - Type", .ignore), ("Organization 1 - Name", .linked(.org, works)),
        ("Organization 1 - Title", .role), ("Address 1 - Formatted", .field(.address)), ("Website 1 - Value", .field(.website)),
        ("Notes", .notes), ("Labels", .tags),
        // Excel and Outlook
        ("First Name", .firstName), ("Last Name", .lastName), ("E-mail Address", .field(.email)), ("Mobile Phone", .field(.phone)),
        ("Company", .linked(.org, works)), ("Job Title", .role), ("Web Page", .field(.website)),
        // Action Network
        ("first_name", .firstName), ("last_name", .lastName), ("email", .field(.email)), ("zip_code", .field(.address)),
        // Mailchimp
        ("Email Address", .field(.email)), ("Phone Number", .field(.phone)), ("Address", .field(.address)), ("TAGS", .tags),
        // Roster's own words
        ("Organization", .linked(.org, member)), ("Pronouns", .field(.pronouns)), ("Engagement", .field(.engagement)),
        ("Follow-up", .field(.followUpOn)), ("Sort Name", .field(.sortName)),
    ] as [(String, ImportTarget)])
    func guessesForCommonHeadings(_ heading: String, _ target: ImportTarget) throws {
        #expect(try test.imports.guess([heading], rows: [["x"]], for: .person) == [target])
    }

    @Test func anOrgsListHasItsOwnWords() throws {
        let headings = ["Organization", "Type", "Website", "Pronouns"]
        #expect(try test.imports.guess(headings, rows: [["Tenants United", "union", "tu.example.org", "they"]], for: .org)
            == [.field(.name), .field(.category), .field(.website), .newColumn(.text)])
    }

    @Test func aColumnOfDrewsIsFoundByName() throws {
        let ward = try test.fields.add(CustomField(kind: .person, name: "Ward", type: .text))
        #expect(try test.imports.guess(["WARD"], rows: [["3"]], for: .person) == [.custom(ward.id)])
    }

    @Test func anyOtherColumnBecomesANewOneOfTheTypeItsValuesHave() throws {
        let headings = ["Signed", "Joined", "Dues", "Shift", "Skills", "Story", "Blog", "Precinct", "Blank"]
        let rows = [
            ["yes", "1/5/2026", "1,200.50", "Day", "Cooking; Driving", "Long\nstory", "https://a.example.org", "0042", ""],
            ["no", "2026-02-01", "15", "Night", "Driving", "Short", "www.b.example.org", "17", ""],
            ["Yes", "March 3, 2026", "-3", "Day", "Cooking", "", "", "0099", ""],
            ["", "", "", "Day", "", "", "", "", ""],
        ]
        #expect(try test.imports.guess(headings, rows: rows, for: .person) == [
            .newColumn(.checkbox), .newColumn(.date), .newColumn(.number), .newColumn(.choice), .newColumn(.multiChoice),
            .newColumn(.longText), .newColumn(.url), .newColumn(.text), .ignore,
        ])
    }

    // MARK: Rows

    @Test func firstAndLastNamesMakeTheNameAndSortName() throws {
        try importing("First Name,Last Name,Email\nJordan,Lee,jordan@example.org\n,,sam@example.org\n,,\n")
        let jordan = try person("Jordan Lee")
        #expect(jordan.sortName == "Lee, Jordan")
        #expect(jordan.email == "jordan@example.org")
        #expect(try person("sam@example.org").email == "sam@example.org")
        #expect(try test.count("record") == 2)
    }

    @Test func aRowWithNoNameOrEmailIsSkippedAndCounted() throws {
        let preview = try preview("Name,Phone\nJordan Lee,555-010-0100\n,555-010-0101\n")
        #expect(preview.rows.map(\.record.name) == ["Jordan Lee"])
        #expect(preview.skipped == 1)
    }

    @Test func moreThanOneColumnForAField() throws {
        let csv = """
            Name,Email,Work Email,Mobile Phone,Home Phone,Street,City,Zip,Notes,Comments
            Jordan Lee,jordan@example.org,jlee@work.example.org,555-010-0100,555-010-0101,1 Main St,Springfield,01234,Met at the rally,Wants a ride
            """
        try importing(csv)
        let jordan = try person("Jordan Lee")
        #expect(jordan.email == "jordan@example.org")
        #expect(jordan.phone == "555-010-0100")
        #expect(jordan.address == "1 Main St, Springfield, 01234")
        #expect(jordan.notes == """
            Notes: Met at the rally

            Comments: Wants a ride

            Other contact info
            Email: jlee@work.example.org
            Phone: 555-010-0101
            """)
    }

    @Test func oneNotesColumnGoesInAsWritten() throws {
        try importing("Name,Notes\nJordan Lee,Met at the rally")
        #expect(try person("Jordan Lee").notes == "Met at the rally")
    }

    /// There's nobody to have the role with, so it would be lost.
    @Test func aRoleWithNoOrgGoesInTheNotes() throws {
        try importing("Name,Email,Title\nSam Roe,sam@example.org,Shop steward")
        #expect(try person("Sam Roe").notes == "Title: Shop steward")
        try importing("Name,Organization,Title,Role\nAnn Poe,,Captain,\nKim Doe,Example Union,Steward,Driver")
        #expect(try person("Ann Poe").notes == "Title: Captain")
        // One link has one role.
        #expect(try person("Kim Doe").notes == "Role: Driver")
        #expect(try test.strings("SELECT role FROM link") == ["Steward"])
    }

    @Test(arguments: ["Membership Type", "Housing Type", "Event Type", "Warning Label"])
    func aColumnOfTypesIsntLeftOut(_ heading: String) throws {
        let (columns, _) = try columns("Name,\(heading)\nSam Roe,Alpha\nAnn Poe,Beta")
        #expect(columns.targets[1] == .newColumn(.text))
    }

    @Test(arguments: ["E-mail 1 - Type", "Phone 1 - Label", "Event 1 - Label", "Custom Field 2 - Label", "Relation 1 - Label", "Phone Type"])
    func whatKindOfPhoneItIsIsLeftOut(_ heading: String) throws {
        let (columns, _) = try columns("Name,\(heading)\nSam Roe,Alpha\nAnn Poe,Beta")
        #expect(columns.targets[1] == .ignore)
    }

    /// Google puts several in one cell, with `:::` between them.
    @Test func severalInOneCellComeApart() throws {
        try importing("""
            Name,E-mail 1 - Value,Phone 1 - Value,Address 1 - Formatted,Website 1 - Value
            Sam Roe,sam@example.org ::: roe@example.org,555-010-0100 ::: 555-010-0101,1 Example St ::: 2 Example St,example.org ::: example.com
            """)
        let sam = try person("Sam Roe")
        #expect(sam.email == "sam@example.org" && sam.phone == "555-010-0100" && sam.address == "1 Example St" && sam.website == "example.org")
        #expect(sam.notes == "Other contact info\nEmail: roe@example.org\nPhone: 555-010-0101\nWebsite: example.com\nAddress: 2 Example St")
    }

    @Test func theSameEmailTwiceIsKeptOnce() throws {
        try importing("Name,Email,Work Email,Phone,Mobile\nSam Roe,sam@example.org,SAM@example.org,555-010-0100,(555) 010-0100")
        #expect(try person("Sam Roe").notes == "")
    }

    @Test func aColumnDeletedSinceTheMatchingGoesInTheNotes() throws {
        let building = try test.fields.add(CustomField(kind: .person, name: "Building", type: .text))
        let (columns, body) = try columns("Name,Building\nSam Roe,North Tower")
        try test.fields.delete(building.id)
        try test.imports.run(test.imports.preview(columns.records(from: body)), tag: nil)
        #expect(try person("Sam Roe").notes == "North Tower")
    }

    /// Reading a date takes a while, so a long column is guessed from some of its values, from all over the file.
    @Test func aLongColumnOfDatesCanHaveOneThatIsnt() throws {
        let rows = (0..<3_000).map { "Person \($0),\($0 == 1_501 ? "soon" : "2026-03-\($0 % 28 + 1)")" }
        let csv = "Name,Joined\n" + rows.joined(separator: "\n")
        #expect(try columns(csv).0.targets[1] == .newColumn(.date))
        #expect(try preview(csv).unfitting == 1)
        // The start alone doesn't say.
        let sorted = "Name,Joined\n" + (0..<3_000).map { "Person \($0),\($0 < 1_000 ? "2026-03-01" : "Neighbor \($0)")" }.joined(separator: "\n")
        #expect(try columns(sorted).0.targets[1] == .newColumn(.text))
    }

    @Test func aNameWrittenTwiceInOneCellIsLinkedOnce() throws {
        let (columns, body) = try columns("Name,Organization\nJordan Lee,Tenants United; TENANTS  united\n", .person, [.field(.name), .linked(.org, Self.member)])
        #expect(columns.records(from: body)[0].links.map(\.name) == ["Tenants United"])
    }

    @Test func tagsAndLinkedRecordsHoldSeveralNames() throws {
        try importing(
            "Name,Tags,Organization,Title\n\"Lee, Jordan\",\"housing, Mutual Aid; * starred\",Tenants United; Food Not Bombs,co-chair",
            .person, [.field(.name), .tags, .linked(.org, Self.member), .role])
        let jordan = try person("Lee, Jordan")
        #expect(jordan.tags.map(\.name) == ["housing", "Mutual Aid"])
        let links = try test.links.links(of: jordan.id)
        #expect(Set(links.map(\.other.name)) == ["Tenants United", "Food Not Bombs"])
        #expect(links.allSatisfy { $0.details.role == "co-chair" && $0.label.text == "member of" })
    }

    // MARK: The preview

    @Test func aRowThatLooksLikeSomeoneSaysWhoAndWhy() throws {
        let jordan = try test.records.create(.person, name: "Jordan Lee")
        try test.records.setText("Jordan@Example.org", of: .email, for: [jordan.id])
        let sam = try test.records.create(.person, name: "Sam Roe")
        try test.records.setText("(555) 010-0100", of: .phone, for: [sam.id])
        _ = try test.records.create(.person, name: "Ana Diaz")
        _ = try test.records.create(.person, name: "Bo Kim")
        let archived = try test.records.create(.person, name: "Cy Young")
        try test.records.archive([archived.id])

        let preview = try preview("""
            Name,Email,Phone
            Someone New,,
            J. Lee,jordan@example.org,
            Samuel Roe,,1-555-010-0100
            ana díaz,,
            Bob Kim,,
            Cy Young,,
            Someone New,,
            Robert Kim,,
            """)
        func lookalike(_ name: String) -> ImportPreview.Lookalike? { preview.rows.first { $0.record.name == name }?.looksLike }
        #expect(lookalike("J. Lee") == .init(name: "Jordan Lee", reason: .email, isInFile: false))
        #expect(lookalike("Samuel Roe") == .init(name: "Sam Roe", reason: .phone, isInFile: false))
        #expect(lookalike("ana díaz") == .init(name: "Ana Diaz", reason: .name, isInFile: false))
        #expect(lookalike("Someone New") == .init(name: "Someone New", reason: .name, isInFile: true))
        #expect(lookalike("Bob Kim") == .init(name: "Bo Kim", reason: .similarName, isInFile: false))
        #expect(lookalike("Cy Young") == nil)
        #expect(lookalike("Robert Kim") == nil)
        #expect(preview.rows.last { $0.record.name == "Someone New" }?.looksLike == nil)
        // The ones that look like someone come first, then the rest, each in the file's order.
        #expect(preview.rows.map(\.record.name) == ["J. Lee", "Samuel Roe", "ana díaz", "Bob Kim", "Someone New", "Someone New", "Cy Young", "Robert Kim"])
        #expect(preview.lookalikes == 5)
        #expect(preview.rows.allSatisfy { !$0.isSkipped })
    }

    @Test func someoneInRosterComesBeforeAnEarlierRowOfTheFile() throws {
        let jordan = try test.records.create(.person, name: "Jordan Lee")
        try test.records.setText("jordan@example.org", of: .email, for: [jordan.id])
        let preview = try preview("Name,Email\nJ. Lee,jordan@example.org\nJ. L.,jordan@example.org")
        #expect(preview.rows.map(\.looksLike) == [
            .init(name: "Jordan Lee", reason: .email, isInFile: false), .init(name: "Jordan Lee", reason: .email, isInFile: false),
        ])
    }

    @Test func allTheLookalikesCanBeSkippedAtOnce() throws {
        try importing("Name,Email\nJordan Lee,jordan@example.org\nSam Roe,sam@example.org")
        var preview = try preview("Name,Email\nJordan Lee,jordan@example.org\nSam Roe,sam@example.org\nAna Diaz,ana@example.org")
        preview.skipLookalikes()
        #expect(preview.rows.filter(\.isSkipped).map(\.record.name) == ["Jordan Lee", "Sam Roe"])
        #expect(preview.toCreate == 1)
        try test.imports.run(preview)
        #expect(try test.count("record") == 3)
    }

    @Test func anEmailSharedByMoreThanTenSaysNothing() throws {
        let rows = (1...11).map { "Person \($0),office@example.org" }.joined(separator: "\n")
        #expect(try preview("Name,Email\n" + rows).lookalikes == 0)
    }

    // MARK: Importing

    /// A chapter and the org it's a chapter of, in one file of orgs.
    @Test func aLinkedNameThatIsAlsoARowOfTheFileLinksToThatRow() throws {
        let chapter = LinkLabel(typeID: BuiltInLinkType.chapterOf.id, isForward: true, text: "chapter of")
        try importing(
            "Name,Chapter Of\nExample Tenants Union North,example tenants union\nExample Tenants Union,\nSample Collective,Sample Collective\n",
            .org, [.field(.name), .linked(.org, chapter)])
        #expect(try test.strings("SELECT name FROM record ORDER BY name") == ["Example Tenants Union", "Example Tenants Union North", "Sample Collective"])
        // Not to itself.
        #expect(try test.count("link") == 1)
    }

    /// The one in Roster comes first, as for any linked name.
    @Test func aLinkedNameInRosterAndInTheFileLinksToTheOneInRoster() throws {
        let union = try test.records.create(.org, name: "Example Tenants Union")
        let chapter = LinkLabel(typeID: BuiltInLinkType.chapterOf.id, isForward: true, text: "chapter of")
        try importing("Name,Chapter Of\nExample Tenants Union North,Example Tenants Union\nExample Tenants Union,\n", .org, [.field(.name), .linked(.org, chapter)])
        let north = try #require(test.strings("SELECT id FROM record WHERE name = 'Example Tenants Union North'").first)
        #expect(try test.links.links(of: north).map(\.other.id) == [union.id])
    }

    /// An export puts an apostrophe before a cell a spreadsheet would run. Importing takes it off again.
    @Test func anApostropheBeforeAFormulaComesOff() throws {
        _ = try importing("Name,Phone,Notes\n'=Jordan,'+1 555 010 0101,'@noted\nSam,'plain,'-2+3\n", .person, [.field(.name), .field(.phone), .notes])
        #expect(try person("=Jordan").phone == "+1 555 010 0101")
        #expect(try person("=Jordan").notes == "@noted")
        #expect(try person("Sam").phone == "'plain")
        #expect(try person("Sam").notes == "-2+3")
    }

    @Test func noRecordThatWasThereChangesAndNoTwoRowsBecomeOne() throws {
        for name in ["Jordan Lee", "Sam Roe"] {
            let id = try test.records.create(.person, name: name).id
            try test.records.setText(name.lowercased().replacing(" ", with: ".") + "@example.org", of: .email, for: [id])
            try test.tags.add(["housing"], to: [id])
        }
        let org = try test.records.create(.org, name: "Tenants United")
        let before = try test.database.everything().filter { ["record", "recordTag", "link", "fieldValue", "tag"].contains($0.key) }
        test.advanceClock()

        let csv = """
            Name,Email,Pronouns,Tags,Organization,Notes
            Jordan Lee,jordan.lee@example.org,they/them,"housing, new",Tenants United,Changed?
            Jordan Lee,jordan.lee@example.org,she/her,housing,Tenants United,Twice
            Sam Roe,sam.roe@example.org,he/him,,Tenants United,
            """
        try importing(csv)
        let after = try test.database.everything()
        for (table, rows) in before { #expect(Set(rows).isSubset(of: Set(after[table] ?? [])), "\(table)") }
        #expect(try test.count("record") == 3 + 3)
        #expect(try test.strings("SELECT count(*) FROM record WHERE name = 'Jordan Lee'") == ["3"])
        #expect(try test.links.links(of: org.id).count == 3)
        #expect(try test.count("tag") == 2)
    }

    @Test func anOrgNamedInFortyRowsIsMadeOnce() throws {
        let rows = (1...40).map { "Person \($0),\($0.isMultiple(of: 2) ? "TENANTS  united" : "Tenants United")" }
        try importing("Name,Organization\n" + rows.joined(separator: "\n"))
        #expect(try test.strings("SELECT name FROM record WHERE kind = 'org'") == ["Tenants United"])
        #expect(try test.count("link") == 40)
    }

    @Test func anOrgWithTheSameNameAsTwoAsksWhich() throws {
        let first = try test.records.create(.org, name: "Tenants United")
        let second = try test.records.create(.org, name: "Tenants United")
        try test.records.setText("union", of: .category, for: [second.id])
        var preview = try preview("Name,Organization\nJordan Lee,Tenants United\nSam Roe,tenants united")
        let name = try #require(preview.ambiguous.keys.first)
        #expect(preview.ambiguous.count == 1)
        #expect(preview.ambiguous[name]?.map(\.id) == [first.id, second.id])
        #expect(preview.ambiguous[name]?.map(\.detail) == [nil, "union"])
        preview.chosen[name] = second.id
        try test.imports.run(preview)
        #expect(try test.links.links(of: second.id).count == 2)
        #expect(try test.links.links(of: first.id).isEmpty)
        #expect(try test.count("record") == 4)
    }

    @Test func aLinkIsntAddedTwice() throws {
        try importing(
            "Name,Organization,Union\nJordan Lee,Tenants United; tenants united,Tenants United",
            .person, [.field(.name), .linked(.org, Self.member), .linked(.org, Self.member)])
        #expect(try test.count("link") == 1)
    }

    @Test func newColumnsOfEachTypeWithTheChoicesInTheFile() throws {
        let csv = """
            Name,Signed,Joined,Dues,Shift,Skills,Story,Blog,Precinct
            Jordan Lee,yes,1/5/2026,"1,200.50",Day,"Cooking; Driving","Long
            story",https://a.example.org,0042
            Sam Roe,no,2026-02-01,soon,Night,Driving,Short,www.b.example.org,17
            """
        let types: [FieldType] = [.checkbox, .date, .number, .choice, .multiChoice, .longText, .url, .text]
        let preview = try preview(csv, .person, [.field(.name)] + types.map { .newColumn($0) })
        #expect(preview.newColumns.map(\.choices) == [[], [], [], ["Day", "Night"], ["Cooking", "Driving"], [], [], []])
        #expect(preview.unfitting == 1)
        try test.imports.run(preview)
        let fields = try test.fields.fields()
        #expect(fields.map(\.name) == ["Signed", "Joined", "Dues", "Shift", "Skills", "Story", "Blog", "Precinct"])
        #expect(fields.map(\.type) == types)
        let jordan = try test.fields.values(ofRecord: try person("Jordan Lee").id)
        let byName = Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0) })
        func text(_ name: String, _ values: [String: String]) -> String { byName[name]!.text(values[byName[name]!.id], locale: Locale(identifier: "en_US")) }
        #expect(["Signed", "Dues", "Shift", "Skills", "Blog", "Precinct"].map { text($0, jordan) }
            == ["✓", "1200.5", "Day", "Cooking, Driving", "https://a.example.org", "0042"])
        #expect(jordan[byName["Joined"]!.id] == "2026-01-05")
        #expect(jordan[byName["Story"]!.id] == "Long\nstory")
        let sam = try person("Sam Roe")
        let samValues = try test.fields.values(ofRecord: sam.id)
        #expect(samValues[byName["Dues"]!.id] == nil)
        // "no" is a box that isn't ticked, not one that doesn't fit.
        #expect(samValues[byName["Signed"]!.id] == nil)
        #expect(sam.notes == "Dues: soon")
    }

    @Test func aNewColumnGetsANameNoOtherColumnHas() throws {
        try test.fields.add(CustomField(kind: .person, name: "Ward", type: .text))
        let preview = try preview("Name,Email,Ward,Ward\nJordan Lee,x,3,4", .person, [.field(.name), .newColumn(.text), .newColumn(.text), .newColumn(.text)])
        #expect(preview.newColumns.map(\.name) == ["Email 2", "Ward 2", "Ward 3"])
        try test.imports.run(preview)
        #expect(try test.fields.fields().map(\.name) == ["Ward", "Email 2", "Ward 2", "Ward 3"])
    }

    @Test func undoSaysWhichColumnsTheImportMade() throws {
        let undo = try importing("Name,Shift\nJordan Lee,Day", .person, [.field(.name), .newColumn(.text)])
        let shift = try #require(try test.fields.fields().first { $0.name == "Shift" })
        #expect(undo.fieldIDs == [shift.id])
        #expect(try undo.applied(to: test.database).fieldIDs == [shift.id])
        #expect(try importing("Name\nSam Roe").fieldIDs.isEmpty)
    }

    @Test func valuesThatDontFitGoInTheNotes() throws {
        let shift = try test.fields.add(CustomField(kind: .person, name: "Shift", type: .choice, choices: [.init(name: "Day")]))
        let csv = "Name,Engagement,Follow-up,Shift\nJordan Lee,Superstar,someday,Night\nSam Roe,LEADER,3/4/2027,day"
        let preview = try preview(csv)
        #expect(preview.unfitting == 2 + 1)
        #expect(preview.rows.map(\.unfitting) == [3, 0])
        try test.imports.run(preview)
        let jordan = try person("Jordan Lee"), sam = try person("Sam Roe")
        let levels = try test.records.engagementLevels(for: .person)
        #expect(jordan.notes == "Engagement: Superstar\nFollow-up: someday\nShift: Night")
        #expect(sam.engagementRank == levels.first { $0.name == "Leader" }?.rank)
        #expect(sam.followUpOn == "2027-03-04")
        #expect(try test.fields.values(ofRecord: sam.id) == [shift.id: shift.choices[0].id])
    }

    @Test(arguments: [
        ("2026-03-04", "2026-03-04"), ("3/4/2026", "2026-03-04"), ("03/04/26", "2026-03-04"), ("March 4, 2026", "2026-03-04"),
        ("Mar 4 2026", "2026-03-04"), ("4 March 2026", "2026-03-04"), ("2026/3/4", "2026-03-04"), ("2026-03-04T23:30:00Z", "2026-03-04"),
        ("13/45/2026", nil), ("soon", nil), ("2026-02-30", nil),
    ] as [(String, String?)])
    func datesAreReadInTheirCommonForms(_ text: String, _ day: String?) {
        #expect(ImportedDate.day(from: text, locale: Locale(identifier: "en_US"), zone: TestDatabase.california) == day)
    }

    @Test func aDayAndMonthTheOtherWayAroundWhereTheMacWritesThemSo() {
        #expect(ImportedDate.day(from: "4/3/2026", locale: Locale(identifier: "en_GB"), zone: .gmt) == "2026-03-04")
    }

    @Test func anEventsStartHasATime() throws {
        try importing("Name,Start,End\nRally,3/4/2026 6:30 PM,2026-03-04", .event)
        let id = try #require(test.strings("SELECT id FROM record").first)
        let rally = try #require(try test.records.record(id: id))
        #expect(rally.startsAt == "2026-03-05T02:30:00.000Z")
        #expect(rally.endsAt == "2026-03-04T20:00:00.000Z")
    }

    @Test func everyoneCanGetATag() throws {
        try importing("Name,Tags\nJordan Lee,housing\nSam Roe,", tag: "Tenant list 2026")
        #expect(try person("Jordan Lee").tags.map(\.name).sorted() == ["Tenant list 2026", "housing"])
        #expect(try person("Sam Roe").tags.map(\.name) == ["Tenant list 2026"])
    }

    // MARK: Stopping and undoing

    @Test func stoppingHalfwayLeavesNothing() throws {
        _ = try test.records.create(.person, name: "Already Here")
        let before = try tables()
        let rows = (1...200).map { "Person \($0),Org \($0 % 3),new tag" }
        let preview = try preview("Name,Organization,Tags\n" + rows.joined(separator: "\n"))
        struct Stop: Error {}
        var calls: [Double] = []
        var stopped = false
        do {
            try test.imports.run(preview, tag: "List") { part in
                calls.append(part)
                if part >= 0.5 { throw Stop() }
            }
        } catch is Stop {
            stopped = true
        }
        #expect(stopped)
        #expect(calls.count > 2 && calls.last! >= 0.5 && calls.last! < 1)
        #expect(try tables() == before)
    }

    @Test func undoLeavesTheDatabaseAsItWasAndTheWordsOutOfTheIndex() throws {
        let org = try test.records.create(.org, name: "Tenants United")
        try test.tags.add(["housing"], to: [org.id])
        let before = try tables()
        let rows = (1...40).map { "Zyxwer\($0) Person,Tenants United; Qwpoiu Org,\"housing, Plokmij\",Day,Ghtyrf story \($0)" }
        let undo = try importing("Name,Organization,Tags,Shift,Story\n" + rows.joined(separator: "\n"), tag: "Mnbvcx")
        #expect(try test.count("record") == 42)
        #expect(undo.recordIDs.count == 41)

        let redo = try undo.applied(to: test.database)
        #expect(try tables() == before)
        for word in ["zyxwer", "qwpoiu", "plokmij", "ghtyrf"] {
            #expect(try test.records.rows(RecordQuery(searchText: word)).isEmpty, "\(word)")
            #expect(try test.strings("SELECT id FROM searchIndex_data WHERE instr(block, CAST('\(word.dropFirst(3))' AS BLOB))") == [], "\(word)")
        }

        _ = try redo.applied(to: test.database)
        #expect(try test.count("record") == 42)
        #expect(try test.records.rows(RecordQuery(searchText: "ghtyrf")).count == 40)
        #expect(try test.fields.fields().map(\.name) == ["Shift", "Story"])
    }
}
