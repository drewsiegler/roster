import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// macOS puts every window's title in the Window menu, which a screen share can see, and offers it to Spotlight for
/// finding windows. So no title may say who or what Drew is looking at. Nor may a tooltip: macOS opens it in a window of its
/// own, and a screen share can see that for a moment before it's hidden.
@MainActor
struct WindowTitleTests {
    @Test func noTitleOrTooltipHasAName() async throws {
        let test = try TestApp(), records = try #require(test.model.records)
        let person = try records.records.create(.person, name: "Secret Person").id, issue = try records.records.create(.issue, name: "Secret Issue").id
        try records.stanceRepository.set(.ally, on: issue, for: [person])
        records.addTags("secret tag", to: [person])
        #expect(try await eventually { !records.tags.isEmpty && !records.issues.isEmpty })
        // Two with the same name, so each shows its email too.
        _ = try records.records.setText("secret@example.org", of: .email, for: [person])
        let twin = try records.records.create(.person, name: "Secret Person").id
        try records.stanceRepository.set(.ally, on: issue, for: [twin])
        let control = TestWindow(Text("Hi").help("A tooltip"))
        #expect(try await eventually { control.tooltips == ["A tooltip"] })
        control.close()
        let window = TestWindow(RecordsView(records: records).frame(width: 1200, height: 700).environment(test.model))
        let places: [(section: RecordsModel.Section, id: String, title: String)] = [
            // The window gets its title only once the list changes, so not People first.
            (.kind(.issue), issue, "Issues"), (.kind(.person), person, "People"), (.spectrum(issue), person, "Spectrum"),
            (.tag(records.tags[0].id), person, "Tagged Records"),
        ]
        for place in places {
            records.section = place.section
            records.selection = [place.id]
            #expect(try await eventually { window.window.title == place.title && records.detail != nil }, "\(place.title)")
            #expect(!window.tooltips.contains { $0.lowercased().contains("secret") })
            records.askToLog()
            #expect(try await eventually { window.window.attachedSheet != nil && window.shows("Secret") })
            #expect(!window.tooltips.contains { $0.lowercased().contains("secret") })
            for other in NSApp.windows { #expect(!"\(other.title) \(other.subtitle)".lowercased().contains("secret")) }
            records.sheet = nil
            #expect(try await eventually { window.window.attachedSheet == nil })
        }
        window.close()
    }
}
