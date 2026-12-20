import Foundation
import Testing
@testable import RosterKit

/// How each type's stored text is read and shown.
struct FieldValueTests {
    private let us = Locale(identifier: "en_US")
    private let germany = Locale(identifier: "de_DE")
    private let red = CustomField.Choice(id: "r", name: "Red")
    private let blue = CustomField.Choice(id: "b", name: "Blue")

    private func field(_ type: FieldType) -> CustomField {
        CustomField(kind: .person, name: "Sample", type: type, choices: type.hasChoices ? [red, blue] : [])
    }

    @Test(arguments: [
        ("1,234.5", "en_US", "1234.5"), ("1.234,5", "de_DE", "1234.5"), ("1234.5", "en_US", "1234.5"), ("1234,5", "de_DE", "1234.5"),
        (" 42 ", "en_US", "42"), ("007", "en_US", "7"), ("-3", "en_US", "-3"), ("\u{2212}3", "en_US", "-3"), ("+3", "en_US", "3"),
        ("1.50", "en_US", "1.5"), (".5", "en_US", "0.5"), ("5.", "en_US", "5"), ("-0", "en_US", "0"), ("0.0", "en_US", "0"),
        ("12,34,567", "en_IN", "1234567"), ("1 234,5", "fr_FR", "1234.5"), ("1\u{202F}234,5", "fr_FR", "1234.5"), ("1’234.5", "de_CH", "1234.5"),
        ("1'234.5", "de_CH", "1234.5"), ("١٢", "ar_EG", "12"), ("12345678901234567890.123", "en_US", "12345678901234567890.123"),
    ])
    func numbersAreReadTheWayTheRegionWritesThem(typed: String, region: String, stored: String) throws {
        #expect(try field(.number).value(typed: typed, locale: Locale(identifier: region)) == stored)
    }

    /// 1,5 is one and a half in Germany, and it must never turn into 15 here.
    @Test(arguments: ["1,5", "12,34", "1,2345", ",123", "1,,234", "abc", "12 apples", "1.2.3", "1e5", "--1", "-", ".", "$5", "0x10", "1-2", "½", "123,456.7,8"])
    func nonsenseIsNotANumber(typed: String) {
        #expect(throws: FieldError.notANumber) { try field(.number).value(typed: typed, locale: us) }
    }

    @Test func aNumberThatIsTooLongIsRefused() {
        #expect(throws: FieldError.notANumber) { try field(.number).value(typed: String(repeating: "9", count: 31), locale: us) }
    }

    @Test func numbersShowWithTheRegionsPoint() throws {
        for (stored, american, german) in [("1234.5", "1234.5", "1234,5"), ("1987", "1987", "1987"), ("-0.125", "-0.125", "-0,125")] {
            #expect(field(.number).text(stored, locale: us) == american)
            #expect(field(.number).text(stored, locale: germany) == german)
            // What shows can be typed again.
            #expect(try field(.number).value(typed: american, locale: us) == stored)
            #expect(try field(.number).value(typed: german, locale: germany) == stored)
        }
    }

    @Test func textIsTidied() throws {
        for type in [FieldType.text, .url] {
            #expect(try field(type).value(typed: "  two\nlines ", locale: us) == "two lines")
            #expect(try field(type).value(typed: " \n ", locale: us) == nil)
        }
        #expect(try field(.longText).value(typed: "\n two\n\nlines \n", locale: us) == "two\n\nlines")
        #expect(try field(.longText).value(typed: "\n", locale: us) == nil)
        #expect(field(.longText).text("two\n\nlines", locale: us) == "two lines")
        #expect(field(.url).text("example.org", locale: us) == "example.org")
    }

    @Test func datesAreDays() throws {
        let field = field(.date)
        #expect(try field.value(typed: "2026-12-19", locale: us) == "2026-12-19")
        #expect(try field.value(typed: "", locale: us) == nil)
        for text in ["2026-02-30", "12/19/26", "2026-12-19T00:00:00.000Z"] {
            #expect(throws: FieldError.notADate) { try field.value(typed: text, locale: us) }
        }
        #expect(field.text("2026-12-19", locale: us) == "Dec 19, 2026")
    }

    @Test func checkboxesAreTickedOrBlank() throws {
        #expect(try field(.checkbox).value(typed: "1", locale: us) == "1")
        for text in ["", "0"] { #expect(try field(.checkbox).value(typed: text, locale: us) == nil) }
        #expect(throws: FieldError.invalidValue) { try field(.checkbox).value(typed: "yes", locale: us) }
        #expect(field(.checkbox).text("1", locale: us) == "✓")
    }

    @Test func choicesAreStoredByID() throws {
        let one = field(.choice), many = field(.multiChoice)
        #expect(try one.value(typed: "b", locale: us) == "b")
        #expect(one.text("b", locale: us) == "Blue")
        #expect(one.choiceIDs(in: "b") == ["b"])
        // In the order Drew put the choices in, whatever order they were ticked in.
        #expect(many.value(choosing: ["b", "r"]) == #"["r","b"]"#)
        #expect(many.value(choosing: []) == nil)
        #expect(one.value(choosing: ["b"]) == "b")
        #expect(many.text(#"["b","r"]"#, locale: us) == "Red, Blue")
        #expect(many.choiceIDs(in: #"["b","r"]"#) == ["r", "b"])
        #expect(throws: FieldError.invalidValue) { try one.value(typed: "Blue", locale: us) }
        #expect(throws: FieldError.invalidValue) { try many.value(typed: #"["b","gone"]"#, locale: us) }
        #expect(throws: FieldError.invalidValue) { try many.value(typed: "b", locale: us) }
    }

    @Test func aBlankShowsNothing() {
        for type in FieldType.allCases {
            #expect(field(type).text(nil, locale: us) == "")
            #expect(field(type).choiceIDs(in: nil) == [])
        }
        // A choice that's gone.
        #expect(field(.choice).text("gone", locale: us) == "")
        #expect(field(.multiChoice).text(#"["gone"]"#, locale: us) == "")
    }
}
