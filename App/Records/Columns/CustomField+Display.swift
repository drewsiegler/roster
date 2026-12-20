import Foundation
import RosterKit

extension FieldType {
    var title: String {
        switch self {
        case .text: "Text"
        case .longText: "Long Text"
        case .number: "Number"
        case .date: "Date"
        case .checkbox: "Checkbox"
        case .choice: "Choice"
        case .multiChoice: "Multiple Choices"
        case .url: "Web Address"
        }
    }

    /// True if it's typed in its cell, or in one line in the detail column.
    var isTypedInPlace: Bool { [.text, .number, .url].contains(self) }

    /// A table column's width before Drew changes it.
    var columnWidth: Double {
        switch self {
        case .text, .url, .multiChoice: 180
        case .longText: 220
        case .choice: 140
        case .date: 120
        case .number: 90
        case .checkbox: 80
        }
    }
}

extension CustomField {
    /// A value the way Drew types it.
    func typed(_ value: String?) -> String {
        switch type {
        case .date: LinkDetails.typed(value)
        case .number: text(value)
        default: value ?? ""
        }
    }

    /// What to store for something Drew typed. Nil if it's blank.
    func stored(_ text: String) throws -> String? {
        guard type == .date else { return try value(typed: text) }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard let date = TypedDate.date(text, isDay: true) else { throw FieldError.notADate }
        return Timestamp.day(from: date)
    }
}

extension FieldError {
    /// Why something that was typed in a record didn't get saved.
    var text: String {
        switch self {
        case .notANumber: "That isn’t a number, so it didn’t change. Type one like 12 or \(3.5.formatted())."
        case .notADate: "That isn’t a date, so it didn’t change. Type one like \(TypedDate.text(.now, isDay: true))."
        default: RecordsModel.Problem.saving
        }
    }
}
