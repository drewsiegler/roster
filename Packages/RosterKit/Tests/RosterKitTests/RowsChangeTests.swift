import Foundation
import Testing
@testable import RosterKit

struct RowsChangeTests {
    /// So undoing it can't take back a change that came later and can't be undone.
    @Test func whatItSetsToTheSameValueIsntPartOfUndoingIt() throws {
        let test = try TestDatabase()
        let id = try test.records.create(.person, name: "Ada").id
        try test.records.setText("ada@example.org", of: .email, for: [id])
        var change = RowsChange()
        change.editing[.init(.record, id)] = ["email": "ada@example.org".databaseValue, "phone": "555-010-0199".databaseValue]
        let undo = try change.applied(to: test.database)
        #expect(undo.editing == [.init(.record, id): ["phone": .null]])
        #expect(try test.records.record(id: id)?.phone == "555-010-0199")
        #expect(try change.applied(to: test.database).isEmpty)
    }
}
