import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Typing and choosing in Drew's own columns.
@MainActor
struct CustomFieldTests {
    private let vault: TestVault
    private let undoManager = {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        return undoManager
    }()

    init() throws { vault = try TestVault() }

    /// Two people, the first one open.
    private func open() throws -> RecordsModel {
        for name in ["Alpha", "Beta"] { _ = try vault.records.create(.person, name: name) }
        let records = RecordsModel(database: vault.database)
        records.undoManager = undoManager
        records.selection = [try id("Alpha")]
        return records
    }

    private func id(_ name: String) throws -> String { try #require(try vault.records.rows(RecordQuery()).first { $0.name == name }?.id) }

    private func saved(_ field: CustomField, _ name: String = "Alpha") throws -> String? { try vault.fields.values(ofRecord: id(name))[field.id] }

    // MARK: Typing

    @Test func whatIsTypedIsSavedTheWayItsTypeIsStored() throws {
        let nick = try vault.addColumn("Nickname"), hours = try vault.addColumn("Hours", .number), joined = try vault.addColumn("Joined", .date)
        let records = try open()
        let day = try #require(Timestamp.date(fromDay: "2026-03-04"))
        for (field, typed, stored) in [(nick, " Al ", "Al"), (hours, 1234.5.formatted(), "1234.5"), (joined, TypedDate.text(day, isDay: true), "2026-03-04")] {
            records.type(typed, in: field)
            #expect(records.text(of: field) == typed)
            #expect(try saved(field) == nil)
            records.saveDrafts()
            #expect(try saved(field) == stored)
        }
        #expect(records.text(of: joined) == TypedDate.text(day, isDay: true))
        #expect(records.text(of: hours) == 1234.5.formatted(.number.grouping(.never)))
        #expect(undoManager.undoMenuItemTitle == "Undo Column Change")
        undoManager.undo()
        #expect(try saved(joined) == nil && saved(hours) == "1234.5")
        undoManager.redo()
        #expect(try saved(joined) == "2026-03-04")
        // Blank clears it.
        records.type("  ", in: hours)
        records.saveDrafts()
        #expect(try saved(hours) == nil)
        #expect(records.problem == nil)
    }

    @Test func whatCannotBeReadNeverReplacesTheOldValue() throws {
        let hours = try vault.addColumn("Hours", .number), joined = try vault.addColumn("Joined", .date)
        let records = try open()
        records.setValue("3", of: hours, for: [try id("Alpha")])
        records.setValue("2026-03-04", of: joined, for: [try id("Alpha")])
        for (field, stored, problem) in [(hours, "3", "isn’t a number"), (joined, "2026-03-04", "isn’t a date")] {
            let before = records.text(of: field)
            records.type("sometime", in: field)
            records.saveDrafts()
            #expect(try saved(field) == stored)
            #expect(records.text(of: field) == before)
            // It says why, but not what was typed. An alert can show up in a screen share for a moment.
            #expect(records.problem?.contains(problem) == true && records.problem?.contains("sometime") == false)
            records.problem = nil
        }
    }

    @Test func lockingSavesWhatIsTyped() throws {
        let nick = try vault.addColumn("Nickname"), hours = try vault.addColumn("Hours", .number)
        let records = try open()
        records.setValue("3", of: hours, for: [try id("Alpha")])
        records.type("Al", in: nick)
        records.type("lots", in: hours)
        records.close()
        #expect(records.problem == nil)
        #expect(try saved(nick) == "Al" && saved(hours) == "3")
    }

    @Test func switchingRecordsSavesToTheRightOne() throws {
        let nick = try vault.addColumn("Nickname")
        let records = try open()
        let alpha = try #require(records.detail)
        records.type("Al", in: nick)
        records.selection = [try id("Beta")]
        #expect(records.text(of: nick) == "")
        // A view can outlast its record for a moment.
        records.type("Late", in: .custom(nick.id), of: alpha.id)
        records.saveDrafts()
        #expect(try saved(nick) == "Al" && saved(nick, "Beta") == nil)
    }

    @Test func typingInAColumnThatIsGoneIsDropped() throws {
        let nick = try vault.addColumn("Nickname")
        let records = try open()
        records.type("Al", in: nick)
        records.deleteColumn(nick.id)
        records.type("Again", in: nick)
        records.saveDrafts()
        #expect(records.problem == nil)
        #expect(try saved(nick) == nil)
    }

    @Test func aValueMovesChanged() throws {
        let van = try vault.addColumn("Van", .checkbox)
        let records = try open()
        let ids = [try id("Alpha"), try id("Beta")]
        records.setValue("1", of: van, for: ids)
        #expect(try saved(van) == "1" && saved(van, "Beta") == "1")
        #expect(records.detailValues == [van.id: "1"])
        undoManager.undo()
        #expect(records.detailValues == [:])
        #expect(try saved(van, "Beta") == nil)
    }
}
