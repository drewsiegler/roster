import RosterKit
import SwiftUI

/// Types when to follow up with the selected records, and what about.
struct SetFollowUpView: View {
    let records: RecordsModel
    @Bindable var entry: FollowUpEntry
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.ids.count == 1 ? "Set Follow-up" : "Set Follow-up for \(entry.ids.count.formatted()) Records").font(.headline)
                if entry.wasInterrupted {
                    Text("Roster locked before this was set.").font(.callout).foregroundStyle(.secondary)
                }
                if entry.replaces > 0 {
                    Text(entry.replaces == 1
                        ? "1 of them has a follow-up already. This replaces it."
                        : "\(entry.replaces.formatted()) of them have follow-ups already. This replaces them.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            FollowUpFields(day: $entry.day, note: $entry.note, onReturn: set).focused($isFocused)
            if let complaint = entry.complaint { Text(complaint).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set", action: set).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .autocorrectionDisabled()
        .writingToolsBehavior(.disabled)
        .onAppear { isFocused = true }
    }

    private func set() {
        if records.save(entry) { dismiss() }
    }
}
