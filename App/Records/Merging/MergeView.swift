import RosterKit
import SwiftUI

/// Merges the selected records into one, which Drew chooses. Only what they disagree on is asked.
struct MergeView: View {
    let records: RecordsModel
    @Bindable var entry: MergeEntry
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isChoosingKept: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Merge \(entry.merge.ids.count.formatted()) \(entry.kind?.plural ?? "Records")").font(.headline)
            if let preview = entry.preview {
                Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                    GridRow {
                        // The pop-up has the same name, for VoiceOver.
                        Text("Keep").accessibilityHidden(true)
                        KeyboardPicker(title: "Keep", selection: $entry.kept, choices: labels(preview.records))
                            .focused($isChoosingKept)
                    }
                    if !preview.conflicts.isEmpty {
                        GridRow {
                            Text("Where they differ, choose what to keep:").foregroundStyle(.secondary).gridCellColumns(2).padding(.top, 4)
                        }
                    }
                    ForEach(preview.conflicts) { conflict in
                        GridRow {
                            Text(title(conflict.column)).accessibilityHidden(true)
                            KeyboardPicker(title: title(conflict.column), selection: choice(conflict), choices: options(conflict, preview))
                        }
                    }
                }
                Text(summary(preview)).fixedSize(horizontal: false, vertical: true)
            }
            if let complaint = entry.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Merge", action: merge).keyboardShortcut(.defaultAction).disabled(entry.preview == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { isChoosingKept = true }
    }

    /// Tells apart records with the same name. The day each was added is there only if nothing else tells them apart.
    private func labels(_ records: [Record]) -> [(value: String, name: String)] {
        let short = records.map { [$0.name, $0.email ?? $0.phone ?? $0.category].compactMap(\.self).joined(separator: " · ") }
        return zip(records, short).map { record, label in
            guard short.filter({ $0 == label }).count > 1, let added = Timestamp.date(from: record.createdAt) else { return (record.id, label) }
            return (record.id, label + " · added " + added.formatted(date: .abbreviated, time: .omitted))
        }
    }

    private func title(_ column: ColumnID) -> String {
        switch column {
        case .field(let field): field.title
        case .custom(let id): records.field(id)?.name ?? ""
        case .stance: ""
        }
    }

    private func choice(_ conflict: Merge.Conflict) -> Binding<String> {
        Binding {
            let chosen = entry.choice(for: conflict)
            return entry.options(for: conflict).first { $0.ids.contains(chosen) }?.ids[0] ?? chosen
        } set: {
            entry.choose($0, for: conflict)
        }
    }

    private func options(_ conflict: Merge.Conflict, _ preview: MergePreview) -> [(value: String, name: String)] {
        entry.options(for: conflict).compactMap { option in
            preview.records.first { $0.id == option.ids[0] }.map { (option.ids[0], text(conflict.column, $0, option.value)) }
        }
    }

    private func text(_ column: ColumnID, _ record: Record, _ value: String) -> String {
        switch column {
        case .field(.followUpOn):
            [record.row.display(.followUpOn, levels: records.levels), record.followUpNote ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        case .field(let field): record.row.display(field, levels: records.levels)
        case .custom(let id): records.field(id)?.text(value) ?? value
        case .stance: value
        }
    }

    private func summary(_ preview: MergePreview) -> String {
        func count(_ number: Int, _ one: String, _ many: String) -> String? {
            number == 0 ? nil : "\(number.formatted()) \(number == 1 ? one : many)"
        }
        let gets = [
            count(preview.links, "link", "links"), count(preview.entries, "log entry", "log entries"),
            count(preview.stances, "stance", "stances"), count(preview.tags, "tag", "tags"),
        ].compactMap(\.self)
        let kept = preview.records.first { $0.id == entry.kept }?.name ?? ""
        let others = preview.records.count - 1
        return [
            gets.isEmpty ? nil : "\(kept) gets \(gets.formatted(.list(type: .and)))",
            preview.conflicts.contains { [.name, .email, .phone, .website, .address].contains($0.column.field) }
                ? "Names and contact info that aren’t kept go in its notes" : nil,
            others == 1 ? "The other one goes to the Archive, as it is now" : "The other \(others.formatted()) go to the Archive, as they are now",
            preview.linksBetween == 0 ? nil
                : preview.linksBetween == 1 ? "The link between them goes away" : "The \(preview.linksBetween.formatted()) links between them go away",
        ].compactMap(\.self).map { $0 + "." }.joined(separator: " ")
    }

    private func merge() {
        if records.save(entry) { dismiss() }
    }
}
