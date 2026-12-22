import RosterKit
import SwiftUI

/// Above the table: search, then whichever filters fit the list. Filters on Drew's columns and on stances are under it.
struct FilterBar: View {
    @Bindable var records: RecordsModel
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            bar
            if !records.chips.isEmpty {
                FlowLayout {
                    ForEach(records.chips, id: \.id) { chip in FilterChip(text: chip.text) { records.removeFilter(chip.id) } }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onChange(of: records.searchRequests) { isSearching = true }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            searchField
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { filters }.fixedSize()
                Menu(records.filterCount == 0 ? "Filters" : "Filters (\(records.filterCount))") { filters }.fixedSize()
            }
            // Gets its space before the search field does.
            .layoutPriority(1)
            // Always there, so the rest doesn't jump.
            Button("Clear") { records.clearFilters() }.disabled(!records.hasFilters)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            NamedTextField("Search", text: $records.searchText)
                .textFieldStyle(.plain)
                .focused($isSearching)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
                .onExitCommand { records.searchText = "" }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 7))
        .frame(minWidth: 120, maxWidth: 320)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var filters: some View {
        if records.spectrumIssueID != nil {
            Picker("Kind", selection: $records.query.kind) {
                Text("People and Orgs").tag(RecordKind?.none)
                Divider()
                ForEach([RecordKind.person, .org], id: \.self) { Text($0.plural).tag(RecordKind?.some($0)) }
            }
            .labelsHidden()
        }
        if records.canFilterByTag {
            Picker("Tag", selection: $records.query.tagID) {
                Text("Any Tag").tag(String?.none)
                Divider()
                ForEach(records.tags) { Text($0.tag.name).tag(String?.some($0.id)) }
            }
            .labelsHidden()
        }
        let engagement = records.engagementFilters(adversarial: false)
        if !engagement.isEmpty {
            Picker("Engagement", selection: $records.query.engagement) {
                Text("Any Engagement").tag(EngagementFilter?.none)
                Divider()
                choices(engagement)
                let adversarial = records.engagementFilters(adversarial: true)
                if !adversarial.isEmpty { Section("Adversarial") { choices(adversarial) } }
            }
            .labelsHidden()
        }
        if case .kind(let kind) = records.section, !records.fields(of: kind).isEmpty || records.canFilterByStance {
            Button("Filter…", action: records.askToFilter)
        }
        // Tab skips these, so they're in the View menu too.
        if records.canShowOnlyOverdue { Toggle("Overdue Follow-up", isOn: $records.isOnlyOverdue) }
        if records.canIncludeArchived { Toggle("Include Archived", isOn: $records.includesArchived) }
    }

    private func choices(_ filters: [(filter: EngagementFilter, name: String)]) -> some View {
        ForEach(filters, id: \.filter) { Text($0.name).tag(EngagementFilter?.some($0.filter)) }
    }
}

extension RecordsModel {
    /// What the engagement filter offers for the open list, from the mildest level.
    func engagementFilters(adversarial: Bool) -> [(filter: EngagementFilter, name: String)] {
        guard case .kind(let kind) = section, let levels = levels[kind]?.filter({ $0.isAdversarial == adversarial }) else { return [] }
        return adversarial
            ? levels.reversed().map { (.opposedAtLeast($0.rank), "\($0.name) or stronger") }
            : levels.map { (.atLeast($0.rank), "\($0.name) or above") }
    }
}
