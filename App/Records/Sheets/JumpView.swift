import RosterKit
import SwiftUI

/// Finds any record by name. Return opens it, and Option-Return links it to whatever is selected.
struct JumpView: View {
    let records: RecordsModel
    let search: RecordSearch
    @Environment(\.dismiss) private var dismiss
    @State private var complaint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Jump to Record").font(.headline)
            RecordFinder(search: search, onChoose: open, onOptionReturn: link) { dismiss() }
            Text(complaint ?? help)
                .font(.callout)
                .foregroundStyle(complaint == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            HStack {
                if canLink {
                    Button("Link…") { if let choice = search.choice { link(choice) } }
                        .keyboardShortcut(.return, modifiers: .option)
                        .disabled(search.choice == nil)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open") { if let choice = search.choice { open(choice) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(search.choice == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onChange(of: search.text) { complaint = nil }
    }

    private var canLink: Bool { !records.targets.isEmpty }

    private var help: String {
        let count = records.targets.count
        if count == 0 { return "Return opens it." }
        return "Return opens it. Option-Return links it to the \(count == 1 ? "selected record" : "\(count.formatted()) selected records")."
    }

    private func open(_ choice: RecordSearch.Choice) {
        guard case .record(let match) = choice else { return }
        dismiss()
        records.open(match.id)
    }

    private func link(_ choice: RecordSearch.Choice) {
        guard canLink, case .record(let match) = choice else { return }
        if records.targets.map(\.id) == [match.id] {
            complaint = "A record can’t be linked to itself. Choose another one."
        } else {
            records.askToLink(to: match)
        }
    }
}
