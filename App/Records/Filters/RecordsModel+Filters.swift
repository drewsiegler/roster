import Foundation
import RosterKit

/// Filtering by columns.
extension RecordsModel {
    /// What the open list can be filtered by.
    var filterColumns: [(column: FilterEntry.Column, name: String)] {
        var columns: [(column: FilterEntry.Column, name: String)] = []
        if spectrumIssueID != nil { columns.append((.kind, "Kind")) }
        if !engagementFilters(adversarial: false).isEmpty { columns.append((.engagement, "Engagement")) }
        if canFilterByTag { columns.append((.tag, "Tag")) }
        if canFilterByStance { columns.append((.stance, "Stance")) }
        if case .kind(let kind) = section { columns += fields(of: kind).map { (.custom($0.id), $0.name) } }
        return columns
    }

    var canFilterByTag: Bool { if case .tag = section { false } else { !tags.isEmpty } }

    /// The issues a stance filter can be about. One in the Archive is there only while it's in use.
    var filterIssues: [RecordMatch] {
        issues.filter { issue in !issue.isArchived || query.stanceFilters.contains { $0.issueID == issue.id } }
    }

    var canFilterByStance: Bool { if case .kind(let kind) = section { kind.hasStances && !filterIssues.isEmpty } else { false } }

    var canFilter: Bool { !filterColumns.isEmpty }

    func askToFilter() {
        saveDrafts()
        let columns = filterColumns.map(\.column)
        // Drew's own first. The others have their own menus in the filter bar.
        guard let first = columns.first(where: { if case .custom = $0 { true } else { false } }) ?? columns.first(where: { $0 == .stance })
            ?? columns.first else { return }
        sheet = .filter(FilterEntry(column: first, query: query, fields: fields, issues: filterIssues))
    }

    func rules(for column: FilterEntry.Column) -> [(value: FilterEntry.Rule, name: String)] {
        switch column {
        case .kind:
            return [(.everything, "People and Orgs"), (.kind(.person), RecordKind.person.plural), (.kind(.org), RecordKind.org.plural)]
        case .engagement:
            let levels = engagementFilters(adversarial: false) + engagementFilters(adversarial: true)
            return [(.everything, "Any Engagement")] + levels.map { (.engagement($0.filter), $0.name) }
        case .tag:
            return [(.everything, "Any Tag")] + tags.map { (.tag($0.id), $0.tag.name) }
        case .stance:
            return [(.isAny, "Any of these"), (.everything, "Everything")]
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
        case .kind: query.kind = if case .kind(let kind) = entry.rule { kind } else { nil }
        case .engagement: query.engagement = if case .engagement(let filter) = entry.rule { filter } else { nil }
        case .tag: query.tagID = if case .tag(let id) = entry.rule { id } else { nil }
        case .stance:
            guard let id = entry.issueID, issue(id) != nil else { return }
            Self.replace({ $0.issueID == id }, in: &query.stanceFilters, with: entry.stanceFilter)
        case .custom(let id):
            let filter = entry.fieldFilter?.fitted(to: fields)
            Self.replace({ $0.fieldID == id }, in: &query.fieldFilters, with: filter)
        }
    }

    /// Keeps the place it had, so the chips don't move.
    private static func replace<Filter>(_ isOld: (Filter) -> Bool, in filters: inout [Filter], with new: Filter?) {
        if let index = filters.firstIndex(where: isOld) {
            filters.replaceSubrange(index...index, with: new.map { [$0] } ?? [])
        } else if let new {
            filters.append(new)
        }
    }

    func removeFilter(_ column: ColumnID) {
        query.fieldFilters.removeAll { $0.fieldID == column.customID }
        query.stanceFilters.removeAll { $0.issueID == column.issueID }
    }

    /// The filters on Drew's columns and on stances, in words.
    var chips: [(id: ColumnID, text: String)] {
        let stances: [(id: ColumnID, text: String)] = query.stanceFilters.compactMap { filter in
            guard let issue = issue(filter.issueID) else { return nil }
            let names = StanceLevel.menuOrder.filter(filter.levels.contains).map(\.title) + (filter.includesUnknown ? ["Unknown"] : [])
            return (.stance(issue.id), "\(issue.stanceTitle): \(Self.anyOf(names))")
        }
        return stances + query.fieldFilters.compactMap { filter in
            guard let field = field(filter.fieldID) else { return nil }
            let isCheckbox = field.type == .checkbox
            let rule = switch filter {
            case .isBlank: isCheckbox ? "not checked" : "blank"
            case .isNotBlank: isCheckbox ? "checked" : "not blank"
            case .isAny(_, let choices): Self.anyOf(field.choices.filter { choices.contains($0.id) }.map(\.name))
            }
            return (.custom(field.id), "\(field.name): \(rule)")
        }
    }

    /// Like "Downtown or North". A long list ends with how many more there are.
    private static func anyOf(_ names: [String]) -> String {
        let shown = names.count > 4 ? names.prefix(3) + ["\(names.count - 3) more"] : names
        return shown.formatted(.list(type: .or))
    }
}
