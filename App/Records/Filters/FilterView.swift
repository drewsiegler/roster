import RosterKit
import SwiftUI

/// Chooses a column, and then what records need to have in it.
struct FilterView: View {
    let records: RecordsModel
    @Bindable var entry: FilterEntry
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private var field: CustomField? { if case .custom(let id) = entry.column { records.field(id) } else { nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Filter").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                GridRow {
                    Text("Column")
                    KeyboardPicker(title: "Column", selection: $entry.column, choices: records.filterColumns.map { ($0.column, $0.name) })
                        .focused($isFocused)
                }
                if entry.column == .stance {
                    GridRow {
                        Text("Issue")
                        KeyboardPicker(title: "Issue", selection: $entry.issueID, choices: records.filterIssues.map { ($0.id, $0.name) })
                    }
                }
                GridRow {
                    Text("Show")
                    KeyboardPicker(title: "Show", selection: $entry.rule, choices: records.rules(for: entry.column))
                }
            }
            if entry.rule == .isAny, let field { choices(field) }
            if entry.rule == .isAny, entry.column == .stance { stances }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Filter") {
                    records.apply(entry)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear { isFocused = true }
    }

    private var stances: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(StanceLevel.menuOrder, id: \.self) { KeyboardToggle($0.title, isOn: $entry.levels.contains($0)) }
            KeyboardToggle("Unknown", isOn: $entry.includesUnknown)
        }
        .padding(2)
    }

    private func choices(_ field: CustomField) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(field.choices) { KeyboardToggle($0.name, isOn: $entry.chosen.contains($0.id)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(2)
        }
        .frame(height: min(CGFloat(field.choices.count) * 22 + 4, 230))
    }
}

private extension Binding {
    /// Whether something is in a set.
    func contains<Element: Hashable & Sendable>(_ element: Element) -> Binding<Bool> where Value == Set<Element> {
        Binding<Bool> { wrappedValue.contains(element) } set: { if $0 { wrappedValue.insert(element) } else { wrappedValue.remove(element) } }
    }
}

/// A filter on one of Drew's columns or on an issue, with a button that takes it off.
struct FilterChip: View {
    let text: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Button("Remove Filter: \(text)", systemImage: "xmark.circle.fill", action: onRemove)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.7), in: .capsule)
    }
}
