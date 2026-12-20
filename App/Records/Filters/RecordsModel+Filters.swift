import Foundation
import RosterKit

/// Filtering by columns.
extension RecordsModel {
    /// What the open list can be filtered by.
    var filterColumns: [(column: FilterEntry.Column, name: String)] {
        var columns: [(column: FilterEntry.Column, name: String)] = []
        if !engagementFilters(adversarial: false).isEmpty { columns.append((.engagement, "Engagement")) }
        if canFilterByTag { columns.append((.tag, "Tag")) }
        if case .kind(let kind) = section { columns += fields(of: kind).map { (.custom($0.id), $0.name) } }
        return columns
    }

    var canFilterByTag: Bool { if case .tag = section { false } else { !tags.isEmpty } }

    var canFilter: Bool { !filterColumns.isEmpty }

    func askToFilter() {
        saveDrafts()
        let columns = filterColumns.map(\.column)
        // Drew's own first. The others have their own menus in the filter bar.
        guard let first = columns.first(where: { if case .custom = $0 { true } else { false } }) ?? columns.first else { return }
        sheet = .filter(FilterEntry(column: first, query: query, fields: fields))
    }

    func rules(for column: FilterEntry.Column) -> [(value: FilterEntry.Rule, name: String)] {
        switch column {
        case .engagement:
            let levels = engagementFilters(adversarial: false) + engagementFilters(adversarial: true)
            return [(.everything, "Any Engagement")] + levels.map { (.engagement($0.filter), $0.name) }
        case .tag:
            return [(.everything, "Any Tag")] + tags.map { (.tag($0.id), $0.tag.name) }
        case .custom(let id):
            switch field(id)?.type {
            case .choice, .multiChoice: return [(.isAny, "Any of these"), (.isBlank, "Blank"), (.isNotBlank, "Not blank"), (.everything, "Everything")]
            case .checkbox: return [(.everything, "Everything"), (.isNotBlank, "Checked"), (.isBlank, "Not checked")]
            default: return [(.everything, "Everything"), (.isBlank, "Blank"), (.isNotBlank, "Not blank")]
            }
        }
    }

    /// Replaces the filter its column has, or takes it off.
    func apply(_ entry: FilterEntry) {
        // The column may have been deleted in Settings.
        guard !isClosed, filterColumns.contains(where: { $0.column == entry.column }) else { return }
        switch entry.column {
        case .engagement: query.engagement = if case .engagement(let filter) = entry.rule { filter } else { nil }
        case .tag: query.tagID = if case .tag(let id) = entry.rule { id } else { nil }
        case .custom(let id):
            let filter = entry.fieldFilter?.fitted(to: fields)
            if let index = query.fieldFilters.firstIndex(where: { $0.fieldID == id }) {
                query.fieldFilters.replaceSubrange(index...index, with: filter.map { [$0] } ?? [])
            } else if let filter {
                query.fieldFilters.append(filter)
            }
        }
    }

    func removeFilter(_ fieldID: String) { query.fieldFilters.removeAll { $0.fieldID == fieldID } }

    /// The filters on Drew's columns, in words.
    var chips: [(id: String, text: String)] {
        query.fieldFilters.compactMap { filter in
            guard let field = field(filter.fieldID) else { return nil }
            let isCheckbox = field.type == .checkbox
            let rule = switch filter {
            case .isBlank: isCheckbox ? "not checked" : "blank"
            case .isNotBlank: isCheckbox ? "checked" : "not blank"
            case .isAny(_, let choices): Self.anyOf(field.choices.filter { choices.contains($0.id) }.map(\.name))
            }
            return (field.id, "\(field.name): \(rule)")
        }
    }

    /// Like "Downtown or North". A long list ends with how many more there are.
    private static func anyOf(_ names: [String]) -> String {
        let shown = names.count > 4 ? names.prefix(3) + ["\(names.count - 3) more"] : names
        return shown.formatted(.list(type: .or))
    }
}
