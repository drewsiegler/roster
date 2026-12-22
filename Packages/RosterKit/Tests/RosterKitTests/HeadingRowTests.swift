import Foundation
import Testing
@testable import RosterKit

/// A spreadsheet's first row can be headings or the first person.
struct HeadingRowTests {
    private let us = Locale(identifier: "en_US")

    @Test(arguments: [
        ["Jordan Lee", "jordan@example.org", "Union"], ["Jordan Lee", "(555) 010-0100"], ["Jordan Lee", "+1 555 010 0100", ""],
        ["https://example.org", "Example Org"], ["Rally", "3/4/2026"], ["Jordan Lee", "2026-03-04"],
        // "Notes" could be a heading, but nobody calls a column by an email, a phone number or a web address.
        ["Notes", "jordan@example.org"], ["Sample Local 1", "Union", "408-555-0100"], ["Test Jordan", "Street", "https://example.org"],
    ])
    func aRowWithSomeonesInfoIsntHeadings(_ row: [String]) {
        #expect(!HeadingRow.isLikely(row, locale: us))
    }

    @Test(arguments: [
        ["Name", "Email"], ["Ward", "Precinct"], ["2024 Dues", "Phone 1", "10-0"], ["First Name", "Zip 95014-1234"], ["Jordan Lee", "Sam Roe"], [""],
        // A sign-in sheet has a column for each meeting.
        ["Name", "1/5/2026", "1/12/2026"],
    ])
    func headingsAreStillHeadings(_ row: [String]) {
        #expect(HeadingRow.isLikely(row, locale: us))
    }

    @Test func aHeadingRosterKnowsIsTold() {
        #expect(HeadingRow.hasKnownHeading(["Test Riley", "Email"]) && HeadingRow.hasKnownHeading(["Name"]))
        #expect(!HeadingRow.hasKnownHeading(["Test Riley Chen", "Sample Tenants Union"]))
    }

    @Test func aColumnOfDrewsIsAHeading() {
        let row = ["Building", "3/4/2026"], building = CustomField(kind: .person, name: "Building", type: .text)
        #expect(!HeadingRow.isLikely(row, locale: us))
        #expect(HeadingRow.isLikely(row, fields: [building], locale: us))
    }

    @Test func withNoHeadingsItGoesByWhatsInTheColumns() throws {
        let test = try TestDatabase()
        let rows = [["7", "Jordan Lee", "jordan@example.org", "555-010-0100", "95014-1234", ""], ["9", "Sam Roe", "", "(555) 010-0101", "95014", ""]]
        #expect(try test.imports.guess(["", "", "", "", "", ""], rows: rows, for: .person)
            == [.newColumn(.number), .field(.name), .field(.email), .field(.phone), .newColumn(.text), .ignore])
        // A ZIP code with its last four digits is nearly as long as a phone number.
        #expect(try test.imports.guess(["", ""], rows: [["Jordan Lee", "95014-1234"], ["Sam Roe", "95112-0003"]], for: .person) == [.field(.name), .newColumn(.text)])
        // With headings, a column that has none isn't taken for the names.
        #expect(try test.imports.guess(["Email", ""], rows: [["jordan@example.org", "Jordan Lee"]], for: .person) == [.field(.email), .newColumn(.text)])
    }
}
