import Foundation
import RosterKit
import Testing
@testable import Roster

/// Dates that Drew types. A date that doesn't exist must be refused, never turned into a different one.
@MainActor
struct TypedDateTests {
    /// This Mac's way of writing a day, with any numbers in it.
    private func written(_ month: Int, _ day: Int, _ year: String) -> String {
        // Every part of this day is different, so each one can be found and replaced.
        TypedDate.text(Timestamp.date(fromDay: "2031-11-23")!, isDay: true)
            .replacing("2031", with: year).replacing("23", with: "D").replacing("11", with: "\(month)").replacing("D", with: "\(day)")
    }

    @Test(arguments: [(6, 31, "2026"), (2, 29, "2027"), (13, 1, "2026"), (0, 0, "2026"), (1, 32, "2026")])
    func daysThatDoNotExistAreRefused(month: Int, day: Int, year: String) {
        #expect(TypedDate.date(written(month, day, year), isDay: true) == nil)
    }

    @Test func anythingAfterTheDateIsRefused() {
        #expect(TypedDate.date(written(1, 2, "2025") + " x", isDay: true) == nil)
        #expect(TypedDate.date(written(1, 2, "2025") + "/7", isDay: true) == nil)
    }

    @Test func realDaysAreRead() throws {
        for (text, day) in [(written(12, 19, "2026"), "2026-12-19"), (written(12, 19, "26"), "2026-12-19"), (written(2, 29, "2028"), "2028-02-29"), (written(1, 2, "2025"), "2025-01-02")] {
            #expect(TypedDate.date(text, isDay: true).map { Timestamp.day(from: $0) } == day, "\(text)")
        }
    }

    @Test func timesAreCheckedToo() throws {
        let date = try #require(TypedDate.date(TypedDate.text(.now, isDay: false), isDay: false))
        let text = TypedDate.text(date, isDay: false)
        #expect(TypedDate.date(text, isDay: false) == date)
        #expect(TypedDate.date(text.lowercased().replacing("\u{202F}", with: " "), isDay: false) == date)
        let day = TypedDate.text(date, isDay: true)
        #expect(text.contains(day))
        #expect(TypedDate.date(text.replacing(day, with: written(6, 31, "2026")), isDay: false) == nil)
    }
}
