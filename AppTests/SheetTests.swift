import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Set Status… and Set Dates…, which are how the keyboard reaches those fields with macOS's default settings.
@MainActor
struct SheetTests {
    private let vault: TestVault
    private let records: RecordsModel

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    init() throws {
        vault = try TestVault()
        records = RecordsModel(database: vault.database)
    }

    private func open(_ kind: RecordKind, names: [String] = ["Sample"]) async throws -> [String] {
        let ids = try names.map { try vault.records.create(kind, name: $0).id }
        records.section = .kind(kind)
        #expect(try await eventually { records.rows.count == ids.count })
        records.selection = Set(ids)
        return ids
    }

    private struct Host: View {
        @Bindable var records: RecordsModel

        var body: some View {
            RecordTable(records: records).frame(width: 600, height: 300)
                .sheet(item: $records.sheet) { SheetView(sheet: $0, records: records) }
        }
    }

    /// Asks from a window like Roster's, and returns the sheet.
    private func sheet(_ ask: () -> Void) async throws -> NSWindow {
        let window = KeyWindow(contentViewController: NSHostingController(rootView: Host(records: records)))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        ask()
        #expect(try await eventually { window.attachedSheet != nil })
        return try #require(window.attachedSheet)
    }

    private func press(_ characters: String, _ code: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: code == 125 ? [.function, .numericPad] : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    }

    private func editor(in window: NSWindow) -> NSTextView? { window.firstResponder as? NSTextView }

    // MARK: Status

    @Test func statusIsOnlyForCampaigns() async throws {
        _ = try await open(.person)
        #expect(!records.canSetStatus)
        records.askForStatus()
        #expect(records.sheet == nil)
        let campaigns = try await open(.campaign, names: ["A", "B"])
        #expect(records.canSetStatus)
        records.askForStatus()
        #expect(records.sheet == .setStatus(ids: campaigns))
    }

    @Test func statusIsSetWithTheKeyboard() async throws {
        let ids = try await open(.campaign, names: ["A", "B"])
        let window = try await sheet { records.askForStatus() }
        #expect(try await eventually { window.firstResponder is NSTableView })
        // It starts on None, which is what they have now. Active is next.
        try press("\u{F701}", 125, in: window)
        try press("\r", 36, in: window)
        #expect(try await eventually { try ids.allSatisfy { try vault.records.record(id: $0)?.status == "active" } })
        #expect(try await eventually { window.sheetParent == nil })
    }

    // MARK: Dates

    @Test func datesAreForOneCampaignOrEvent() async throws {
        _ = try await open(.person)
        #expect(!records.canSetDates)
        let ids = try await open(.event, names: ["A", "B"])
        #expect(!records.canSetDates)
        records.selection = [ids[0]]
        #expect(records.canSetDates)
        records.askForDates()
        #expect(records.sheet == .setDates(id: ids[0]))
    }

    @Test(arguments: [RecordKind.campaign, .event])
    func datesAreTyped(kind: RecordKind) async throws {
        let id = try await open(kind)[0]
        let isDay = kind == .campaign
        let start = try #require(TypedDate.date(TypedDate.text(.now, isDay: isDay), isDay: isDay))
        let end = start.addingTimeInterval(48 * 3600)
        let window = try await sheet { records.askForDates() }
        #expect(try await eventually { editor(in: window) != nil })
        editor(in: window)?.insertText(TypedDate.text(start, isDay: isDay), replacementRange: NSRange(location: NSNotFound, length: 0))
        try press("\t", 48, in: window)
        editor(in: window)?.insertText(TypedDate.text(end, isDay: isDay), replacementRange: NSRange(location: NSNotFound, length: 0))
        try press("\r", 36, in: window)
        #expect(try await eventually { try vault.records.record(id: id)?.endsAt == DateRow.text(end, isDay: isDay) })
        #expect(try vault.records.record(id: id)?.startsAt == DateRow.text(start, isDay: isDay))
        #expect(try await eventually { window.sheetParent == nil })
    }

    @Test func unreadableDatesAreNotSaved() throws {
        #expect(TypedDate.date("soon", isDay: true) == nil)
        #expect(TypedDate.date("", isDay: true) == nil)
        // Two-digit years mean this century.
        let calendar = Calendar.current
        let short = TypedDate.text(.now, isDay: true).replacing("\(calendar.component(.year, from: .now))", with: "\(calendar.component(.year, from: .now) % 100)")
        #expect(TypedDate.date(short, isDay: true).map { calendar.component(.year, from: $0) } == calendar.component(.year, from: .now))
    }

    @Test func emptyDatesAreCleared() async throws {
        let id = try await open(.campaign)[0]
        #expect(records.setDates(starts: TypedDate.text(.now, isDay: true), ends: "", of: id) == nil)
        #expect(try vault.records.record(id: id)?.startsAt != nil)
        #expect(records.setDates(starts: "soon", ends: "", of: id) != nil)
        #expect(try vault.records.record(id: id)?.startsAt != nil)
        #expect(records.setDates(starts: "", ends: "", of: id) == nil)
        #expect(try vault.records.record(id: id)?.startsAt == nil)
    }
}
