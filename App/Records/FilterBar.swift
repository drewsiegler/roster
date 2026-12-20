import RosterKit
import SwiftUI

/// Above the table: search, then whichever filters fit the list.
struct FilterBar: View {
    @Bindable var records: RecordsModel
    @FocusState private var isSearching: Bool

    var body: some View {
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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onChange(of: records.searchRequests) { isSearching = true }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search", text: $records.searchText)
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
        if case .tag = records.section {} else if !records.tags.isEmpty {
            Picker("Tag", selection: $records.query.tagID) {
                Text("Any Tag").tag(String?.none)
                Divider()
                ForEach(records.tags) { Text($0.tag.name).tag(String?.some($0.id)) }
            }
            .labelsHidden()
        }
        if case .kind(let kind) = records.section, let levels = records.levels[kind] {
            Picker("Engagement", selection: $records.query.minimumEngagement) {
                Text("Any Engagement").tag(Int?.none)
                Divider()
                ForEach(levels.filter { !$0.isAdversarial }) { Text("\($0.name) or above").tag(Int?.some($0.rank)) }
            }
            .labelsHidden()
        }
        if records.section != .archive {
            Toggle("Overdue Follow-up", isOn: $records.isOnlyOverdue)
        }
        // The lists Roster keeps by itself never have any.
        if records.section != .archive, records.query.smartList == nil {
            Toggle("Include Archived", isOn: Binding {
                records.query.scope == .includingArchived
            } set: {
                records.query.scope = $0 ? .includingArchived : .active
            })
        }
    }
}
