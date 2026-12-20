import Foundation
import Testing
@testable import RosterKit

struct LastContactTests {
    private let test: TestDatabase
    private let person: String

    init() throws {
        test = try TestDatabase()
        person = try test.records.create(.person, name: "Sample").id
    }

    @discardableResult
    private func log(_ day: Int, _ type: InteractionType = .call) throws -> LogChange {
        try test.interactions.save(LogDraft(details: .init(type: type, occurredAt: at(day)), participants: [.record(person)]))
    }

    private func at(_ day: Int) -> String { "2027-01-\(day < 10 ? "0" : "")\(day)T12:00:00.000Z" }

    /// The same from the table and from the detail column.
    private func lastContact() throws -> String? {
        let row = try test.records.rows(RecordQuery(needsLastContact: true)).first?.lastContactAt
        #expect(try test.records.record(id: person)?.lastContactAt == row)
        return row
    }

    @Test func itIsTheLatestAndNotesDoNotCount() throws {
        #expect(try lastContact() == nil)
        try log(9, .note)
        #expect(try lastContact() == nil)
        try log(5)
        try log(7, .email)
        try log(2, .meeting)
        #expect(try lastContact() == at(7))
    }

    @Test func itFollowsEditsDeletesAndUndo() throws {
        try log(2)
        try log(7)
        let entry = try #require(test.interactions.interactions(of: person).first)
        var edit = LogDraft(editing: entry.id, details: entry.details, participants: [.record(person)])
        edit.details.type = .note
        let undoEdit = try test.interactions.save(edit)
        #expect(try lastContact() == at(2))
        _ = try undoEdit.applied(to: test.database)
        #expect(try lastContact() == at(7))
        let undoDelete = try test.interactions.delete(entry.id)
        #expect(try lastContact() == at(2))
        _ = try undoDelete.applied(to: test.database)
        #expect(try lastContact() == at(7))
    }

    /// Reading the whole log takes time, so lists that don't show it leave it out.
    @Test func listsReadTheLogOnlyWhenTheyNeedIt() throws {
        try log(7)
        #expect(try test.records.rows(RecordQuery()).first?.lastContactAt == nil)
        #expect(try test.records.rows(RecordQuery(sort: RecordSort(field: .lastContact))).first?.lastContactAt == at(7))
    }

    /// Nobody has waited longer than someone who was never contacted.
    @Test func neverCountsAsTheLongestAgo() throws {
        for (name, day) in [("A Never", nil), ("B Never", nil), ("Old", 2), ("New", 9)] as [(String, Int?)] {
            let id = try test.records.create(.org, name: name).id
            if let day { try test.interactions.save(LogDraft(details: .init(occurredAt: at(day)), participants: [.record(id)])) }
        }
        func names(ascending: Bool) throws -> [String] {
            try test.records.rows(RecordQuery(kind: .org, sort: RecordSort(field: .lastContact, ascending: ascending))).map(\.name)
        }
        #expect(try names(ascending: true) == ["A Never", "B Never", "Old", "New"])
        #expect(try names(ascending: false) == ["New", "Old", "A Never", "B Never"])
    }

    @Test(.timeLimit(.minutes(1))) func theTableHearsAboutNewEntries() async throws {
        var updates = test.records.observeRows(RecordQuery(needsLastContact: true)).makeAsyncIterator()
        #expect(try await updates.next()?.first?.lastContactAt == nil)
        try log(7)
        #expect(try await updates.next()?.first?.lastContactAt == at(7))
        var detail = test.records.observeRecord(id: person).makeAsyncIterator()
        #expect(try await detail.next()??.lastContactAt == at(7))
        try log(8)
        #expect(try await detail.next()??.lastContactAt == at(8))
    }
}
