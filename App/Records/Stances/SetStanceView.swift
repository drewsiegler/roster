import RosterKit
import SwiftUI

/// Records where the selected people and orgs stand on an issue.
struct SetStanceView: View {
    let records: RecordsModel
    @Bindable var entry: StanceEntry
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    private enum Field { case issue, name, level }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.ids.count == 1 ? "Set Stance" : "Set Stance for \(entry.ids.count.formatted()) Records").font(.headline)
                if entry.wasInterrupted {
                    Text("Roster locked before this was set.").font(.callout).foregroundStyle(.secondary)
                }
            }
            fields
            if let complaint = entry.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set", action: set).keyboardShortcut(.defaultAction).disabled(!entry.canSet)
            }
        }
        .padding(20)
        .frame(width: 400)
        .autocorrectionDisabled()
        .writingToolsBehavior(.disabled)
        .onAppear {
            focus = switch entry.choice {
            case .none: .issue
            case .new: .name
            case .issue: .level
            }
        }
    }

    private var fields: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            GridRow {
                Text("Issue")
                KeyboardPicker(title: "Issue", selection: $entry.choice, choices: issues).focused($focus, equals: .issue)
            }
            if entry.isNewIssue {
                GridRow {
                    Text("Name")
                    field("Name", $entry.newIssue, "Like Rent Stabilization").focused($focus, equals: .name)
                }
            }
            GridRow(alignment: .top) {
                Text("Stance").padding(.top, 5)
                VStack(alignment: .leading, spacing: 4) {
                    List(StanceLevel.menuOrder, id: \.self, selection: $entry.level) { level in
                        HStack(spacing: 8) {
                            Circle().fill(level.color).frame(width: 9, height: 9).accessibilityHidden(true)
                            Text(level.title)
                        }
                        .listRowSeparator(.hidden)
                    }
                    .listStyle(.bordered)
                    .frame(height: 124)
                    .focused($focus, equals: .level)
                    .accessibilityLabel("Stance")
                    if let now = entry.now { Text(now).font(.caption).foregroundStyle(.secondary) }
                }
            }
            GridRow {
                Text("Since")
                field("Date", $entry.day, "Today").frame(width: 120)
            }
            GridRow {
                Text("Note")
                field("Note", $entry.note, "Optional, like how you know")
            }
        }
    }

    private var issues: [(value: StanceEntry.Choice, name: String)] {
        (entry.choice == .none ? [(.none, "Choose…")] : []) + entry.issues.map { (.issue($0.id), $0.name) } + [(.new, "New Issue…")]
    }

    private func field(_ title: String, _ text: Binding<String>, _ prompt: String) -> some View {
        NamedTextField(title, text: text, prompt: Text(prompt)).labelsHidden().textFieldStyle(.roundedBorder)
    }

    private func set() {
        if records.save(entry) { dismiss() }
    }
}
