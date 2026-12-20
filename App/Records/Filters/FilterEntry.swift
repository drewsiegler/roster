import Foundation
import Observation
import RosterKit

/// What Drew is choosing in Filter…. Each column has one filter, so choosing a column shows the one it has now.
@MainActor
@Observable
final class FilterEntry {
    enum Column: Hashable {
        case engagement, tag
        /// - Parameter: A `CustomField`'s ID.
        case custom(String)
    }

    enum Rule: Hashable {
        /// No filter.
        case everything
        case isAny, isBlank, isNotBlank
        case engagement(EngagementFilter)
        case tag(String)
    }

    var column: Column {
        didSet { if column != oldValue { load() } }
    }
    var rule = Rule.everything
    /// The IDs of the choices for `isAny`.
    var chosen: Set<String> = []
    /// The filters there were when the sheet opened.
    @ObservationIgnored private let query: RecordQuery
    @ObservationIgnored private var fields: [CustomField]

    init(column: Column, query: RecordQuery, fields: [CustomField]) {
        self.column = column
        self.query = query
        self.fields = fields
        load()
    }

    private func load() {
        chosen = []
        switch column {
        case .engagement: rule = query.engagement.map(Rule.engagement) ?? .everything
        case .tag: rule = query.tagID.map(Rule.tag) ?? .everything
        case .custom(let id):
            switch query.fieldFilters.first(where: { $0.fieldID == id }) {
            case .isAny(_, let choices):
                rule = .isAny
                chosen = choices
            case .isBlank: rule = .isBlank
            case .isNotBlank: rule = .isNotBlank
            // Ready to tick some.
            case nil: rule = fields.first { $0.id == id }?.type.hasChoices == true ? .isAny : .everything
            }
        }
    }

    /// The filter for one of Drew's columns. Nil for none.
    var fieldFilter: FieldFilter? {
        guard case .custom(let id) = column else { return nil }
        return switch rule {
        case .isAny: chosen.isEmpty ? nil : .isAny(id, of: chosen)
        case .isBlank: .isBlank(id)
        case .isNotBlank: .isNotBlank(id)
        case .everything, .engagement, .tag: nil
        }
    }

    /// Lets go of the names. The window can outlast its sheet.
    func forget() {
        fields = []
        chosen = []
    }
}

extension FilterEntry: Equatable {
    nonisolated static func == (a: FilterEntry, b: FilterEntry) -> Bool { a === b }
}
