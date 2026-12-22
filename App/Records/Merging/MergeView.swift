import RosterKit
import SwiftUI

/// Merges the selected records into one, which Drew chooses. Only what they disagree on is asked.
struct MergeView: View {
    let records: RecordsModel
    @Bindable var entry: MergeEntry
    @FocusState private var isChoosingKept: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Merge \(entry.merge.ids.count.formatted()) \(entry.kind?.plural ?? "Records")").font(.headline)
            if let preview = entry.preview {
                // Drew can have any number of columns, and the buttons have to stay on the screen.
                if preview.conflicts.count > Self.mostWithoutScrolling {
                    // The last row that shows is cut in half, so it's clear that there are more.
                    ScrollView { choices(preview).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 396)
                } else {
                    choices(preview)
                }
                Text(summary(preview)).fixedSize(horizontal: false, vertical: true)
            }
            if let complaint = entry.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { records.leave(entry) }.keyboardShortcut(.cancelAction)
                Button("Merge", action: merge).keyboardShortcut(.defaultAction).disabled(entry.preview == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { isChoosingKept = true }
    }

    private func choices(_ preview: MergePreview) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            GridRow {
                // The pop-up has the same name, for VoiceOver.
                Text("Keep").accessibilityHidden(true)
                KeyboardPicker(title: "Keep", selection: $entry.kept, choices: labels(preview.records))
                    .focused($isChoosingKept)
            }
            if !preview.conflicts.isEmpty {
                GridRow {
                    Text(preview.conflicts.count > Self.mostWithoutScrolling
                        ? "They differ in \(preview.conflicts.count.formatted()) places. Choose what to keep:" : "Where they differ, choose what to keep:")
                        .foregroundStyle(.secondary).gridCellColumns(2).padding(.top, 4)
                }
            }
            ForEach(preview.conflicts) { conflict in
                GridRow {
                    Text(title(conflict.column)).accessibilityHidden(true)
                    KeyboardPicker(title: title(conflict.column), selection: choice(conflict), choices: options(conflict, preview))
                }
            }
        }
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

    /// Whether Drew chose something else over what the kept record says. Names and contact info have their own sentence.
    private func isReplacing(_ conflict: Merge.Conflict) -> Bool {
        guard !Self.listed.contains(conflict.column.field), conflict.column.field != .sortName, conflict.values[entry.kept] != nil else { return false }
        let chosen = entry.choice(for: conflict)
        return entry.options(for: conflict).first { $0.ids.contains(chosen) }?.ids.contains(entry.kept) == false
    }

    private static let mostWithoutScrolling = 10
    private static let listed: [RecordField?] = [.name, .email, .phone, .website, .address]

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
        let isListing = preview.conflicts.contains { Self.listed.contains($0.column.field) }, isReplacing = preview.conflicts.contains(where: isReplacing)
        return [
            gets.isEmpty ? nil : "\(kept) gets \(gets.formatted(.list(type: .and)))",
            isListing && isReplacing ? "Names and contact info that aren’t kept, and what you replace on \(kept), go in its notes"
                : isListing ? "Names and contact info that aren’t kept go in its notes"
                : isReplacing ? "What you replace on \(kept) goes in its notes" : nil,
            others == 1 ? "The other one goes to the Archive, as it is now" : "The other \(others.formatted()) go to the Archive, as they are now",
            preview.linksBetween == 0 ? nil
                : preview.linksBetween == 1 ? "The link between them goes away" : "The \(preview.linksBetween.formatted()) links between them go away",
        ].compactMap(\.self).map { $0 + "." }.joined(separator: " ")
    }

    private func merge() {
        if records.save(entry) { records.leave(entry) }
    }
}
