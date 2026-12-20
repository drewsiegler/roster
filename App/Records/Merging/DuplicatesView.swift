import RosterKit
import SwiftUI

/// Records that may be the same. Nothing changes until Drew merges them or says they aren't the same.
struct DuplicatesView: View {
    let records: RecordsModel
    @Bindable var list: DuplicatesList
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isInList: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Find Duplicates").font(.headline)
                Spacer()
                KeyboardPicker(title: "Kind", selection: $list.kind, choices: RecordKind.allCases.map { ($0, $0.plural) }).fixedSize()
            }
            if list.groups.isEmpty {
                Text("No likely duplicates among \(list.kind.plural.lowercased()).")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                List(list.groups, selection: $list.selection) { group in
                    HStack {
                        Text(group.names.joined(separator: ", ")).lineLimit(1).truncationMode(.tail)
                        Spacer()
                        Text(reason(group.reason)).foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 240)
                .focused($isInList)
                Text(summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let complaint = list.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Not the Same") { records.keepApart(list) }.disabled(list.selected == nil)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Merge…") { records.askToMerge(list) }.keyboardShortcut(.defaultAction).disabled(list.selected == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { isInList = true }
    }

    private var summary: String {
        let count = list.groups.count
        return "\(count.formatted()) \(count == 1 ? "group" : "groups") that may be the same. Nothing changes until you merge them."
    }

    private func reason(_ reason: DuplicateGroup.Reason) -> String {
        switch reason {
        case .email: "Same email"
        case .phone: "Same phone"
        case .name: "Same name"
        case .similarName: "Similar name"
        }
    }
}
