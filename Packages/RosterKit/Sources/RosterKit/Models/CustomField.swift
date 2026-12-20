import Foundation

/// A column Drew added to one kind of record.
public struct CustomField: Identifiable, Hashable, Sendable {
    public struct Choice: Codable, Identifiable, Hashable, Sendable {
        /// What records store, so a choice can be renamed without touching them.
        public let id: String
        public var name: String

        public init(id: String = UUID().uuidString, name: String) {
            self.id = id
            self.name = name
        }
    }

    public let id: String
    public var kind: RecordKind
    public var name: String
    public var type: FieldType
    /// In Drew's order. Empty unless the type has choices.
    public var choices: [Choice]

    public init(id: String = UUID().uuidString, kind: RecordKind, name: String, type: FieldType, choices: [Choice] = []) {
        self.id = id
        self.kind = kind
        self.name = name
        self.type = type
        self.choices = choices
    }
}

public enum FieldType: String, CaseIterable, Codable, Sendable {
    case text, longText, number, date, checkbox, choice, multiChoice, url

    public var hasChoices: Bool { self == .choice || self == .multiChoice }

    /// The ones search looks through. The triggers in `SearchIndex` name them too.
    var isSearched: Bool { self == .text || self == .longText }

    /// Any other change could lose what's in the column.
    public func canBecome(_ other: FieldType) -> Bool { self == other || (isSearched && other.isSearched) }
}

public enum FieldError: Error, Equatable {
    case emptyName
    /// Another column of that kind has the name, or one of Roster's own does.
    case nameTaken
    case noChoices
    /// Two choices have the same name.
    case choiceTaken
    /// Records have choices that would go.
    case losesChoices([String], count: Int)
    case typeCannotChange
    /// The column is gone, or it's for another kind of record.
    case doesNotApply
    case notANumber
    case notADate
    case invalidValue
}
