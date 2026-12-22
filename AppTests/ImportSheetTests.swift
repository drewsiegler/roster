import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// File → Import CSV… and Import vCards…: matching the columns or choosing how to link companies, checking the rows,
/// and saving. An import only adds records.
@MainActor
struct ImportSheetTests {
    private let vault: TestVault
    private let records: RecordsModel

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    private var importing: ImportModel? { if case .importing(let model) = records.sheet { model } else { nil } }

    private func file(_ name: String, _ text: String) throws -> URL { try file(name, Data(text.utf8)) }

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = vault.folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    private func people() throws -> [String] { try vault.records.rows(RecordQuery(kind: .person)).map(\.name).sorted() }

    private func undoManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        records.undoManager = manager
        return manager
    }

    /// Opens the file, and goes on to the rows.
    private func previewing(_ text: String) async throws -> ImportModel {
        await records.startImport([try file("people.csv", text)])
        let model = try #require(importing)
        await model.showPreview()
        #expect(model.step == .previewing)
        return model
    }

    /// Return reaches a step's button a moment after the button shows.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    private func save(_ model: ImportModel) async {
        records.runImport(model)
        await model.work?.value
    }

    /// A link dropped on the window. Nothing is loaded: Roster never uses the network.
    @Test(arguments: ["http://127.0.0.1:9/people.csv", "http://127.0.0.1:9/people.vcf"])
    func aWebLinkIsRefused(_ link: String) async throws {
        await records.startImport([try #require(URL(string: link))])
        #expect(records.sheet == nil && records.problem == "Roster only imports files on your Mac. Download it first, then import the file.")
    }

    @Test func aFirstRowThatIsAPersonIsImported() async throws {
        await records.startImport([try file("people.csv", "Jordan Lee,jordan@example.org\nSam Roe,sam@example.org")])
        let model = try #require(importing)
        #expect(!model.hasHeadings && model.rowCount == 2 && model.targets == [.field(.name), .field(.email)])
        #expect(model.columnName(0) == "Column 1" && model.samples == ["Jordan Lee", "jordan@example.org"])
        // Ticking it takes the first row for headings, and unticking it takes that back.
        model.hasHeadings = true
        #expect(model.rowCount == 1 && model.columnName(0) == "Jordan Lee" && model.samples == ["Sam Roe", "sam@example.org"])
        model.hasHeadings = false
        #expect(model.rowCount == 2 && model.targets == [.field(.name), .field(.email)])
        await model.showPreview()
        await save(model)
        #expect(try people() == ["Jordan Lee", "Sam Roe"])
    }

    @Test func oneRowWithNoHeadingsCanBeImported() async throws {
        await records.startImport([try file("people.csv", "Jordan Lee,jordan@example.org")])
        let model = try #require(importing)
        #expect(!model.hasHeadings && !model.canHaveHeadings && model.rowCount == 1)
    }

    @Test(arguments: ["Test Riley Chen,Sample Tenants Union", "Sample Local 1,Union,408-555-0100"])
    func oneRowIsOnlyHeadingsIfRosterKnowsOne(row: String) async throws {
        await records.startImport([try file("people.csv", row)])
        let model = try #require(importing, "\(records.problem ?? "nothing opened")")
        #expect(!model.hasHeadings && !model.canHaveHeadings && model.rowCount == 1)
    }

    @Test func theFirstRowCanBeSwitchedWithTheKeyboard() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        await records.startImport([try file("people.csv", "Name,Email\nJordan Lee,jordan@example.org")])
        #expect(try await eventually { window.shows("The first row has headings") })
        let model = try #require(importing)
        #expect(model.hasHeadings)
        try await settle()
        for _ in 0..<4 where model.hasHeadings {
            try window.press(.tab)
            try window.press(.space)
        }
        #expect(!model.hasHeadings)
        // Locking forgets the row it was keeping.
        records.close()
        #expect(model.rowCount == 0 && model.headings.isEmpty)
        model.hasHeadings = true
        #expect(model.headings.isEmpty)
    }

    @Test func manyNamesToChooseBetweenScroll() async throws {
        for number in 1...25 { for _ in 1...2 { _ = try vault.records.create(.org, name: "Org \(number)") } }
        let model = try await previewing("Name,Organization\n" + (1...25).map { "Person \($0),Org \($0)" }.joined(separator: "\n"))
        #expect(model.ambiguousNames.count == 25)
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        #expect(try await eventually { window.window.attachedSheet != nil && window.shows("Check the Rows") })
        #expect(window.shows("25 names match more than one record."))
        #expect(try #require(window.window.attachedSheet).frame.height < 700)
    }

    /// The acceptance file: a byte order mark, quotes, line breaks inside cells and an Organization column.
    private static let messy = "\u{FEFF}" + #"""
        First Name,Last Name,E-mail Address,Organization,Notes
        Jordan,Lee,jordan@example.org,Tenants United,"Met at the rally,
        wants a ride"
        "Sam ""Sammy""",Roe,sam@example.org,Tenants United; Food Not Bombs,
        Ana,Diaz,,Food Not Bombs,Speaks Spanish
        """#

    @Test func theMessyFileImportsAsPeopleLinkedToOrgs() async throws {
        await records.startImport([try file("people.csv", Self.messy)])
        let model = try #require(importing)
        #expect(model.kind == .person)
        #expect(model.headings == ["First Name", "Last Name", "E-mail Address", "Organization", "Notes"])
        #expect(model.samples == ["Jordan", "Lee", "jordan@example.org", "Tenants United", "Met at the rally,\nwants a ride"])
        #expect(model.rowCount == 3)
        await model.showPreview()
        #expect(model.preview.toCreate == 3)
        await save(model)
        #expect(model.step == .done && model.added == 3)
        #expect(try people() == ["Ana Diaz", "Jordan Lee", "Sam \"Sammy\" Roe"])
        #expect(Set(try vault.records.rows(RecordQuery(kind: .org)).map(\.name)) == ["Tenants United", "Food Not Bombs"])
        let rows = try vault.records.rows(RecordQuery(kind: .person))
        let sam = try #require(rows.first { $0.name.hasPrefix("Sam") })
        #expect(Set(try vault.links.links(of: sam.id).map(\.other.name)) == ["Tenants United", "Food Not Bombs"])
        let jordanRow = try #require(rows.first { $0.name == "Jordan Lee" })
        let jordan = try #require(try vault.records.record(id: jordanRow.id))
        #expect(jordan.email == "jordan@example.org")
        #expect(jordan.notes == "Met at the rally,\nwants a ride")
    }

    @Test(arguments: [
        ("book.xlsx", Data([0x50, 0x4B, 0x03, 0x04, 0, 0]), "That’s an Excel file. Save it as CSV first"),
        ("book.numbers", Data("x".utf8), "That’s a Numbers file. Export it as CSV first"),
        ("cards.vcf", Data("Name,Email\nJordan Lee,\n".utf8), "That file isn’t contact cards."),
        ("cards.vcf", Data(), "That file is empty."),
        ("cards.vcf", Data("BEGIN:VCARD\nFN:Jordan Lee\n".utf8), "None of the cards can be read."),
        ("empty.csv", Data(), "That file is empty."),
        ("photo.csv", Data([0x89, 0x50, 0x4E, 0x47, 0, 0]), "That file isn’t a spreadsheet saved as CSV."),
        ("quote.csv", Data("Name\n\"Jordan\nLee".utf8), "A quote that opens on line 2 never closes"),
        ("headings.csv", Data("Name,Email\n".utf8), "That file has headings but no rows under them. Check that it’s the right file."),
    ] as [(String, Data, String)])
    func aFileThatCantBeImportedSaysWhatToDo(_ name: String, _ data: Data, _ message: String) async throws {
        await records.startImport([try file(name, data)])
        #expect(records.sheet == nil)
        #expect(records.problem?.hasPrefix(message) == true, "\(records.problem ?? "nothing")")
    }

    @Test func aFileOverFiftyMegabytesIsntRead() async throws {
        let url = try file("huge.csv", "Name\n")
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(DelimitedText.largestFile + 1))
        try handle.close()
        await records.startImport([url])
        #expect(records.problem?.hasPrefix("That file is too big.") == true)
    }

    @Test func severalFilesAtOnceAreTurnedAway() async throws {
        await records.startImport([try file("a.csv", "Name\nJordan Lee"), try file("b.csv", "Name\nSam Roe")])
        #expect(records.sheet == nil)
        #expect(records.problem == "Roster imports one spreadsheet at a time. Import them one by one.")
    }

    @Test func cardsAndSpreadsheetsAreImportedSeparately() async throws {
        await records.startImport([try file("a.vcf", Self.cards), try file("b.csv", "Name\nSam Roe")])
        #expect(records.sheet == nil)
        #expect(records.problem == "Import contact cards and spreadsheets separately.")
    }

    @Test func cardsOverFiveHundredMegabytesArentRead() async throws {
        let url = try file("huge.vcf", Self.cards)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(ContactCards.largestFiles + 1))
        try handle.close()
        // It can't be opened, so the message can only be this one if Roster never tried to read it.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        await records.startImport([url])
        #expect(records.problem?.hasPrefix("Those cards are too big to import at once.") == true, "\(records.problem ?? "nothing")")
    }

    @Test func aFileDroppedWhileTheWindowAsksSomethingElseIsIgnored() async throws {
        records.askToFindDuplicates()
        let sheet = records.sheet
        await records.startImport([try file("p.csv", "Name\nJordan Lee")])
        #expect(records.sheet == sheet && records.problem == nil)
    }

    /// Closing the other sheet while the file is read doesn't let the dropped file in after all.
    @Test func aFileDroppedWhileTheWindowAsksSomethingElseStaysIgnoredWhenThatCloses() async throws {
        records.askToFindDuplicates()
        let url = try file("p.csv", "Name,Email\n" + (0..<49_000).map { "Person \($0),p\($0)@example.org" }.joined(separator: "\n"))
        let reading = Task { await records.startImport([url]) }
        try await Task.sleep(for: .milliseconds(20))
        records.sheet = nil
        await reading.value
        #expect(records.sheet == nil)
    }

    @Test func choosingAnotherKindGuessesTheColumnsAgain() async throws {
        await records.startImport([try file("o.csv", "Organization,Website\nTenants United,https://t.example.org\n")])
        let model = try #require(importing)
        let member = try #require(try vault.links.types().first { $0.id == BuiltInLinkType.memberOf.id }).label(isForward: true)
        #expect(model.targets == [.linked(.org, member), .field(.website)])
        #expect(model.choices.contains { $0.value == .firstName })
        model.kind = .org
        #expect(model.targets == [.field(.name), .field(.website)])
        #expect(model.choices.contains { $0.value == .field(.category) })
        #expect(!model.choices.contains { $0.value == .firstName })
    }

    /// The rows shown have to follow the columns as they are when Next is pressed.
    @Test func changingAColumnWhileItComparesShowsNoRowsAndSaysItsComparing() async throws {
        let text = "Name,Email\n" + (0..<40_000).map { "Person \($0),person\($0)@example.org" }.joined(separator: "\n")
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        await records.startImport([try file("big.csv", text)])
        let model = try #require(importing)
        let comparing = Task { await model.showPreview() }
        #expect(try await eventually { model.isWorking })
        // A big file takes a few seconds, so it says what it's doing.
        #expect(try await eventually { window.shows("Comparing the rows…") })
        model.targets[1] = .ignore
        await comparing.value
        #expect(model.step == .matching)
        await model.showPreview()
        #expect(model.step == .previewing)
    }

    @Test func oneRowIsSpokenOfAsOne() async throws {
        _ = try vault.records.create(.person, name: "Jordan Lee")
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        let model = try await previewing("Name,Email,Tags\nJordan Lee,,\n,,housing\nSam Roe,,\n")
        #expect(model.summary.contains("1 looks like someone in Roster or earlier in the file, and it’s listed first."), "\(model.summary)")
        #expect(model.summary.contains("1 with no name or email is left out."), "\(model.summary)")
        await save(model)
        #expect(try await eventually { window.shows("1 of them looks like someone in Roster or earlier in the file.") })
        #expect(!window.texts.contains { $0.contains("….") })
    }

    @Test func itStartsAsTheKindOfRecordShowing() async throws {
        records.section = .kind(.org)
        await records.startImport([try file("o.csv", "Name\nTenants United\n")])
        #expect(importing?.kind == .org)
    }

    @Test func itAsksForTheNamesBeforeShowingTheRows() async throws {
        await records.startImport([try file("p.csv", "Name,Phone\nJordan Lee,555-010-0100\n")])
        let model = try #require(importing)
        model.targets = [.ignore, .field(.phone)]
        await model.showPreview()
        #expect(model.step == .matching)
        #expect(model.complaint == "Choose which column has the names.")
    }

    @Test func rowsCanBeSkippedOneByOneOrAllThatLookLikeSomeone() async throws {
        let jordan = try vault.records.create(.person, name: "Jordan Lee")
        try vault.records.setText("jordan@example.org", of: .email, for: [jordan.id])
        let model = try await previewing("Name,Email\nSam Roe,\nJ. Lee,jordan@example.org\nAna Diaz,\n")
        #expect(model.preview.rows.map(\.record.name) == ["J. Lee", "Sam Roe", "Ana Diaz"])
        #expect(model.lookalikeText(of: model.preview.rows[0]) == "Looks like Jordan Lee (same email)")
        model.selection = [model.preview.rows[1].id]
        model.toggleSelected()
        #expect(model.preview.rows.map(\.isSkipped) == [false, true, false])
        model.toggleSelected()
        #expect(model.preview.rows.map(\.isSkipped) == [false, false, false])
        model.skipLookalikes()
        #expect(model.preview.rows.map(\.isSkipped) == [true, false, false])
        await save(model)
        #expect(model.added == 2 && model.addedLookalikes == 0)
        #expect(try people() == ["Ana Diaz", "Jordan Lee", "Sam Roe"])
    }

    @Test func anOrgNameThatTwoRecordsHaveAsksWhich() async throws {
        _ = try vault.records.create(.org, name: "Tenants United")
        let second = try vault.records.create(.org, name: "Tenants United")
        let model = try await previewing("Name,Organization\nJordan Lee,Tenants United\n")
        let name = try #require(model.ambiguousNames.first)
        #expect(model.ambiguousNames.count == 1)
        model.preview.chosen[name] = second.id
        await save(model)
        let jordan = try #require(try vault.records.rows(RecordQuery(kind: .person)).first)
        #expect(try vault.links.links(of: jordan.id).map(\.other.id) == [second.id])
    }

    @Test func findDuplicatesAtTheEndListsWhatLooksAlike() async throws {
        _ = try vault.records.create(.org, name: "Tenants United")
        await records.startImport([try file("orgs.csv", "Name\nTENANTS UNITED\nFood Not Bombs\n")])
        let model = try #require(importing)
        #expect(model.kind == .person)
        model.kind = .org
        await model.showPreview()
        await save(model)
        #expect(model.added == 2 && model.addedLookalikes == 1)
        records.findDuplicates(after: model)
        guard case .duplicates(let list) = records.sheet else { return #expect(Bool(false), "Find Duplicates didn’t open") }
        #expect(list.kind == .org && list.groups.count == 1)
    }

    @Test func aBackupThatFailsStopsTheImport() async throws {
        struct Full: Error {}
        records.backUp = { throw Full() }
        let model = try await previewing("Name\nJordan Lee\n")
        await save(model)
        #expect(model.step == .previewing)
        #expect(model.complaint == "Roster couldn’t make a backup first, so nothing was imported. Check that your Mac has free space, then try again.")
        #expect(try people().isEmpty)
    }

    @Test func theWindowKeepsRespondingWhileItSaves() async throws {
        let rows = (0..<5_000).map { "Person \($0),p\($0)@example.org,Org \($0 % 50)" }
        let model = try await previewing("Name,Email,Organization\n" + rows.joined(separator: "\n"))
        records.runImport(model)
        #expect(model.step == .importing)
        var longest = Duration.zero, last = ContinuousClock.now, seen: Set<Double> = []
        while model.step == .importing {
            try await Task.sleep(for: .milliseconds(5))
            longest = max(longest, ContinuousClock.now - last)
            last = .now
            seen.insert(model.progress)
        }
        #expect(model.step == .done && model.added == 5_000)
        #expect(longest < .milliseconds(250), "\(longest)")
        #expect(seen.count > 2)
    }

    @Test(arguments: [ImportModel.Step.matching, .previewing])
    func lockingClosesItAndForgetsTheFile(_ step: ImportModel.Step) async throws {
        await records.startImport([try file("p.csv", "Name\nJordan Lee\n")])
        let model = try #require(importing)
        if step == .previewing { await model.showPreview() }
        records.close()
        #expect(records.sheet == nil)
        #expect(model.rowCount == 0 && model.headings.isEmpty && model.samples.isEmpty && model.targets.isEmpty && model.preview.rows.isEmpty)
    }

    @Test func lockingWhileTheFileIsReadOpensNothing() async throws {
        // Big enough to take a while to read.
        let url = try file("p.csv", "Name,Email\n" + (0..<49_000).map { "Person \($0),p\($0)@example.org" }.joined(separator: "\n"))
        let reading = Task { await records.startImport([url]) }
        try await Task.sleep(for: .milliseconds(20))
        records.close()
        await reading.value
        #expect(records.sheet == nil)
    }

    @Test func lockingWhileItSavesSavesNothing() async throws {
        let rows = (0..<5_000).map { "Person \($0)" }
        let model = try await previewing("Name\n" + rows.joined(separator: "\n"))
        records.runImport(model)
        #expect(try await eventually { model.progress > 0 })
        records.close()
        await model.work?.value
        #expect(try people().isEmpty)
    }

    @Test func stoppingWhileItSavesSavesNothingAndCanStartAgain() async throws {
        let rows = (0..<5_000).map { "Person \($0)" }
        let model = try await previewing("Name\n" + rows.joined(separator: "\n"))
        records.runImport(model)
        #expect(try await eventually { model.progress > 0 })
        model.stopSaving()
        await model.work?.value
        #expect(model.step == .previewing && model.complaint == nil)
        #expect(try people().isEmpty)
        await save(model)
        #expect(model.step == .done)
        #expect(try people().count == 5_000)
    }

    @Test func undoTakesAwayWhatItMadeForGoodAndRedoBringsItBack() async throws {
        let undo = undoManager()
        let model = try await previewing("Name,Organization,Shift\nJordan Lee,Tenants United,Day\n")
        await save(model)
        #expect(undo.undoActionName == "Import")
        let jordan = try #require(try vault.records.rows(RecordQuery(kind: .person)).first)
        let shift = try #require(records.fields(of: .person).first)
        #expect(shift.name == "Shift" && records.isShown(shift))
        undo.undo()
        #expect(try vault.records.record(id: jordan.id) == nil)
        #expect(try vault.records.rows(RecordQuery(kind: .org)).isEmpty)
        #expect(records.fields(of: .person).isEmpty)
        undo.redo()
        #expect(try people() == ["Jordan Lee"])
        #expect(records.fields(of: .person).map(\.name) == ["Shift"])
        #expect(records.fields(of: .person).allSatisfy(records.isShown))
    }

    // MARK: Contact cards

    /// A person at a company, the company's own card, and a person with no company. All made up.
    private static let cards = """
        BEGIN:VCARD
        VERSION:3.0
        N:Example;Jordan;;;
        FN:Jordan Example
        ORG:Example Tenants Union;
        TITLE:Co-chair
        EMAIL;type=INTERNET;type=pref:jordan@example.org
        END:VCARD
        BEGIN:VCARD
        VERSION:3.0
        N:;;;;
        FN:Example Tenants Union
        ORG:Example Tenants Union;
        X-ABShowAs:COMPANY
        END:VCARD
        BEGIN:VCARD
        VERSION:3.0
        FN:Sam Roe
        CATEGORIES:housing
        END:VCARD

        """

    private func orgs() throws -> [String] { try vault.records.rows(RecordQuery(kind: .org)).map(\.name).sorted() }

    @Test func contactCardsImportAsPeopleLinkedToTheirCompanies() async throws {
        await records.startImport([try file("people.vcf", Self.cards)])
        let model = try #require(importing)
        #expect(model.isCards && model.step == .matching)
        #expect(model.rowCount == 3 && model.damaged == 0)
        #expect(model.orgLabel?.typeID == BuiltInLinkType.worksAt.id && model.orgLabel?.isForward == true)
        #expect(model.orgLabels.contains { $0.typeID == BuiltInLinkType.memberOf.id })
        await model.showPreview()
        #expect(model.step == .previewing && model.preview.toCreate == 3)
        #expect(model.summary.hasPrefix("3 cards."))
        await save(model)
        #expect(model.step == .done)
        #expect(model.addedText == "Added 2 people and 1 org.")
        #expect(try people() == ["Jordan Example", "Sam Roe"])
        #expect(try orgs() == ["Example Tenants Union"])
        let jordan = try #require(try vault.records.rows(RecordQuery(kind: .person)).first { $0.name == "Jordan Example" })
        let links = try vault.links.links(of: jordan.id)
        #expect(links.map(\.other.name) == ["Example Tenants Union"] && links.map(\.details.role) == ["Co-chair"])
    }

    @Test func theCompanyLinkIsTheOneChosen() async throws {
        await records.startImport([try file("people.vcf", Self.cards)])
        let model = try #require(importing)
        let member = try #require(model.orgLabels.first { $0.typeID == BuiltInLinkType.memberOf.id })
        model.orgLabel = member
        await model.showPreview()
        await save(model)
        let jordan = try #require(try vault.records.rows(RecordQuery(kind: .person)).first { $0.name == "Jordan Example" })
        #expect(try vault.links.links(of: jordan.id).map(\.label.typeID) == [BuiltInLinkType.memberOf.id])
    }

    @Test func severalFilesOfCardsImportTogetherAndDamagedOnesAreCounted() async throws {
        let damaged = "BEGIN:VCARD\nFN:Cut Off\nBEGIN:VCARD\nFN:Ana Diaz\nEND:VCARD\n"
        await records.startImport([try file("a.vcf", Self.cards), try file("b.vcf", damaged)])
        let model = try #require(importing)
        #expect(model.rowCount == 4 && model.damaged == 1)
        #expect(model.cardsText == "The files have 4 cards. 1 card is damaged, so it’s left out. Nothing is saved until you import.")
        await model.showPreview()
        await save(model)
        #expect(try people() == ["Ana Diaz", "Jordan Example", "Sam Roe"])
        #expect(model.addedText == "Added 3 people and 1 org.")
        #expect(model.unencryptedText == "The files you imported aren’t encrypted.")
    }

    /// The cards shown have to be linked the way the picker says when Next is pressed.
    @Test func changingTheCompanyLinkWhileItComparesShowsNoCards() async throws {
        let text = (0..<40_000).map { "BEGIN:VCARD\nFN:Person \($0)\nEMAIL:person\($0)@example.org\nORG:Org \($0 % 40)\nEND:VCARD\n" }.joined()
        await records.startImport([try file("big.vcf", text)])
        let model = try #require(importing)
        let member = try #require(model.orgLabels.first { $0.typeID == BuiltInLinkType.memberOf.id })
        let comparing = Task { await model.showPreview() }
        #expect(try await eventually { model.isWorking })
        model.orgLabel = member
        await comparing.value
        #expect(model.step == .matching)
        await model.showPreview()
        #expect(model.step == .previewing)
        #expect(model.preview.rows.first?.record.links.map(\.label) == [member])
    }

    @Test func findDuplicatesAfterCardsLooksAmongPeople() async throws {
        _ = try vault.records.create(.person, name: "Sam Roe")
        await records.startImport([try file("people.vcf", Self.cards)])
        let model = try #require(importing)
        await model.showPreview()
        await save(model)
        #expect(model.addedLookalikes == 1)
        records.findDuplicates(after: model)
        guard case .duplicates(let list) = records.sheet else { return #expect(Bool(false), "Find Duplicates didn’t open") }
        #expect(list.kind == .person && list.groups.count == 1)
    }

    /// The company's own card looks like the org that's there, and nobody else looks like anyone.
    @Test func findDuplicatesAfterCardsLooksAmongOrgsWhenThoseLookAlike() async throws {
        _ = try vault.records.create(.org, name: "Example Tenants Union")
        await records.startImport([try file("people.vcf", Self.cards)])
        let model = try #require(importing)
        await model.showPreview()
        await save(model)
        #expect(model.addedLookalikes == 1)
        records.findDuplicates(after: model)
        guard case .duplicates(let list) = records.sheet else { return #expect(Bool(false), "Find Duplicates didn’t open") }
        #expect(list.kind == .org && list.groups.count == 1)
    }

    @Test func lockingClosesItAndForgetsTheCards() async throws {
        await records.startImport([try file("people.vcf", Self.cards)])
        let model = try #require(importing)
        await model.showPreview()
        records.close()
        #expect(records.sheet == nil)
        #expect(model.rowCount == 0 && model.preview.rows.isEmpty)
    }

    /// Before Drew imports, so nothing goes missing without a word. `onlyWhatTheSheetNamesComesIn` checks that it's true.
    @Test func itSaysWhatCardsLeaveOut() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        await records.startImport([try file("people.vcf", Self.cards)])
        #expect(try await eventually { window.shows("Import vCards") })
        #expect(window.shows("Roster imports names, companies, a job title, emails, phones, websites, addresses, notes, and groups as tags."))
        #expect(window.shows("Everything else is left out, like photos, birthdays, nicknames, departments, social media, related people, and labels like “mobile” or “work”."))
    }

    @Test func cardsCanBeImportedWithTheKeyboardAlone() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        await records.startImport([try file("people.vcf", Self.cards)])
        #expect(try await eventually { window.shows("Import vCards") && window.isEnabled("Next") })
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { window.shows("Check the Cards") && window.isEnabled("Import 3 Cards") })
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { window.shows("Added 2 people and 1 org.") && window.isEnabled("Done") })
        #expect(window.shows("The file you imported isn’t encrypted."))
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { records.sheet == nil })
    }

    @Test func itCanBeDoneWithTheKeyboardAlone() async throws {
        let window = TestWindow(Host(records: records))
        defer { window.close() }
        await records.startImport([try file("p.csv", "Name,Email\nJordan Lee,jordan@example.org\nSam Roe,\n")])
        #expect(try await eventually { window.shows("Match the Columns") && window.isEnabled("Next") })
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { window.shows("Check the Rows") && window.isEnabled("Import 2 People") })
        let model = try #require(importing)
        // The list asks for the keyboard as it appears.
        #expect(try await eventually { window.front.firstResponder is NSTableView })
        try window.press(.space)
        #expect(try await eventually { model.preview.rows.map(\.isSkipped) == [true, false] && window.isEnabled("Import 1 Person") })
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { window.shows("Added 1 person.") && window.isEnabled("Done") })
        #expect(window.shows("The file you imported isn’t encrypted."))
        try await settle()
        try window.press(.enter)
        #expect(try await eventually { records.sheet == nil })
        #expect(try people() == ["Sam Roe"])
    }
}
