import Foundation
import Testing
@testable import RosterKit

/// Exports are plaintext files Drew chooses to write: the list that shows as CSV, or everything as JSON.
struct ExportTests {
    private let test: TestDatabase

    init() throws { test = try TestDatabase() }

    private func readBack(_ rows: [[String]]) throws -> [[String]] { try DelimitedText.rows(in: DelimitedText.csv(rows)) }

    /// What Quick Log keeps of an entry that isn't saved yet.
    private func draft(_ summary: String, _ id: String) -> LogDraft {
        LogDraft(
            details: InteractionDetails(type: .call, occurredAt: "2027-01-14T20:00:00.000Z", summary: summary, body: ""),
            participants: [.record(id)], followUp: nil, followUpFor: [], addsAttendees: false, unfinishedName: "", isAboutFollowUp: false)
    }

    // MARK: CSV

    /// Excel reads a file as UTF-8 only when it starts with the mark.
    @Test func aCSVStartsWithAByteOrderMarkAndEndsLinesTheWindowsWay() {
        let data = DelimitedText.csv([["Name", "Email"], ["Jordan Example", "jordan@example.org"]])
        #expect(data.starts(with: [0xEF, 0xBB, 0xBF]))
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == "Name,Email\r\nJordan Example,jordan@example.org\r\n")
    }

    @Test func onlyCellsThatNeedQuotesGetThem() {
        let data = DelimitedText.csv([["a,b", "say \"hi\"", "one\ntwo", " padded", "a; b", "plain", ""]])
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == "\"a,b\",\"say \"\"hi\"\"\",\"one\ntwo\",\" padded\",\"a; b\",plain,\r\n")
    }

    @Test func whatIsWrittenReadsBackTheSame() throws {
        let rows = [
            ["Name", "Notes", "Tags", "Choices"],
            ["Sam \"Sammy\" Roe", "Line one\nline two, with a comma", "housing, food", "Spanish; English; French"],
            ["Renée Placeholder", "", "café", "one; two; three; four"],
            ["", "Only notes", "", ""],
        ]
        #expect(try readBack(rows) == rows)
    }

    /// An imported list could hide a formula that sends data out when the file is opened in Excel.
    @Test func aCellASpreadsheetWouldRunGetsAnApostrophe() throws {
        let cells = ["=1+1", "@SUM(A1)", "\tindented", "+HYPERLINK(\"https://example.org\")", "-2+3", "=cmd|' /C calc'!A0", "-", "+", "-A1"]
        #expect(try readBack([cells]) == [cells.map { "'" + $0 }])
        #expect(DelimitedText.guarded("\rreturn") == "'\rreturn")
    }

    @Test func phoneNumbersAndNegativeNumbersStayAsTheyAre() throws {
        let cells = ["+1 (555) 010-0106", "+1-555-010-0106", "-12.50", "-1,234", "555-010-0101", "Jordan", "it’s =fine", "'quoted"]
        #expect(try readBack([cells]) == [cells])
    }

    // MARK: JSON

    @Test func everythingHasEveryRowOfEveryTableButDraftsLayoutsAndSearch() throws {
        let jordan = try test.records.create(.person, name: "Jordan Example")
        let sam = try test.records.create(.person, name: "Sam Roe")
        let union = try test.records.create(.org, name: "Example Tenants Union")
        let rent = try test.records.create(.issue, name: "Rent")
        try test.records.setText("jordan@example.org", of: .email, for: [jordan.id])
        _ = try test.records.archive([sam.id])
        try test.tags.add(["housing"], to: [jordan.id])
        let unit = try test.fields.add(CustomField(kind: .person, name: "Unit", type: .number))
        try test.fields.set("12", of: unit.id, for: [jordan.id])
        _ = try test.links.link([jordan.id], to: .record(union.id), as: LinkLabel(typeID: BuiltInLinkType.memberOf.id, isForward: true, text: "member of"), LinkDetails(role: "co-chair"))
        _ = try test.addInteraction("Called about the rally", with: [jordan.id, sam.id])
        _ = try test.stances.set(.ally, on: rent.id, for: [jordan.id], note: "Signed the letter")
        _ = try test.merges.keepApart([jordan.id, sam.id])
        try LayoutRepository(test.database).save(TableLayout(columns: [.init(id: .field(.name), width: 100, isVisible: true)]), for: "people")
        try test.drafts.save(draft("half a note", jordan.id))

        let file = try #require(try JSONSerialization.jsonObject(with: test.exports.everything()) as? [String: Any])
        #expect(file["app"] as? String == "Roster" && file["format"] as? Int == 1)
        #expect(file["exportedAt"] as? String == Timestamp.string(from: test.now))
        let tables = try #require(file["tables"] as? [String: [[String: Any]]])
        let all = try test.strings("SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'searchIndex%'")
        #expect(Set(tables.keys) == Set(all).subtracting(["draft", "tableLayout", "searchEntry", "grdb_migrations"]))
        for (name, rows) in tables { #expect(try rows.count == test.count(name), "\(name)") }
        for name in ["record", "recordTag", "fieldDefinition", "fieldValue", "link", "interaction", "interactionParticipant", "stance", "notDuplicate"] {
            #expect(tables[name]?.isEmpty == false, "\(name)")
        }
        let record = try #require(tables["record"]?.first { $0["id"] as? String == jordan.id })
        #expect(record["name"] as? String == "Jordan Example" && record["email"] as? String == "jordan@example.org")
        #expect(record["archivedAt"] is NSNull)
        #expect(tables["record"]?.first { $0["id"] as? String == sam.id }?["archivedAt"] is String)
        #expect(tables["engagementLevel"]?.first?["rank"] is Int)
    }

    @Test func nothingSecretOrTemporaryIsInIt() throws {
        let jordan = try test.records.create(.person, name: "Jordan Example")
        try test.drafts.save(draft("a draft nobody saved", jordan.id))
        let text = String(decoding: try test.exports.everything(), as: UTF8.self)
        #expect(!text.contains("a draft nobody saved"))
        #expect(text.contains("Jordan Example"))
    }
}
