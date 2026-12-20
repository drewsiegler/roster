import Foundation
import Observation
import RosterKit

/// What Drew is choosing in Filter…. Each column has one filter, so choosing a column shows the one it has now.
@MainActor
@Observable
final class FilterEntry {
    enum Column: Hashable {
        case kind, engagement, tag, stance
        /// - Parameter: A `CustomField`'s ID.
        case custom(String)
    }

    enum Rule: Hashable {
        /// No filter.
        case everything
        case isAny, isBlank, isNotBlank
        case kind(RecordKind)
        case engagement(EngagementFilter)
        case tag(String)
    }

    var column: Column {
        didSet { if column != oldValue { load() } }
    }
    var rule = Rule.everything
    /// The IDs of the choices for `isAny`.
    var chosen: Set<String> = []
    /// What a stance is about. Each issue has its own filter.
    var issueID: String? {
        didSet { if issueID != oldValue, column == .stance { load() } }
    }
    /// The stances for `isAny`, and whether nobody knowing counts too.
    var levels: Set<StanceLevel> = []
    var includesUnknown = false
    /// The filters there were when the sheet opened.
    @ObservationIgnored private(set) var query: RecordQuery
    @ObservationIgnored private var fields: [CustomField]

    /// - Parameter issues: The ones to choose from.
    init(column: Column, query: RecordQuery, fields: [CustomField], issues: [RecordMatch] = []) {
        self.column = column
        self.query = query
        self.fields = fields
        issueID = query.stanceFilters.first?.issueID ?? issues.first?.id
        load()
    }

    private func load() {
        chosen = []
        levels = []
        includesUnknown = false
        switch column {
        case .stance:
            rule = .isAny
            if let filter = query.stanceFilters.first(where: { $0.issueID == issueID }) { (levels, includesUnknown) = (filter.levels, filter.includesUnknown) }
        case .kind: rule = query.kind.map(Rule.kind) ?? .everything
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
        case .everything, .kind, .engagement, .tag: nil
        }
    }

    /// The filter for an issue. Nil for none.
    var stanceFilter: StanceFilter? {
        guard column == .stance, rule == .isAny, let issueID, includesUnknown || !levels.isEmpty else { return nil }
        return StanceFilter(issueID: issueID, levels: levels, includesUnknown: includesUnknown)
    }

    /// Lets go of the names. The window can outlast its sheet.
    func forget() {
        fields = []
        chosen = []
        // What's in the search field can be a name.
        query = RecordQuery()
    }
}

extension FilterEntry: Equatable {
    nonisolated static func == (a: FilterEntry, b: FilterEntry) -> Bool { a === b }
}
