import RosterKit
import SwiftUI

struct SidebarView: View {
    let records: RecordsModel

    var body: some View {
        List(selection: section) {
            Section("Records") {
                ForEach(RecordKind.allCases, id: \.self) { kind in
                    Label(kind.plural, systemImage: kind.symbol)
                        .badge(records.counts[kind] ?? 0)
                        .tag(RecordsModel.Section.kind(kind))
                }
            }
            Section("Lists") {
                Label("Follow-ups", systemImage: "bell")
                    .badge(records.overdueCount)
                    .help(records.overdueCount == 0 ? "None are overdue" : "\(records.overdueCount.formatted()) overdue")
                    .tag(RecordsModel.Section.followUps)
                Label("Archive", systemImage: "archivebox").tag(RecordsModel.Section.archive)
            }
            if !records.tags.isEmpty {
                Section("Tags") {
                    ForEach(records.tags) { use in
                        Label(use.tag.name, systemImage: "tag")
                            .badge(use.count)
                            .tag(RecordsModel.Section.tag(use.id))
                            .contextMenu {
                                Button("Rename…") { records.sheet = .renameTag(use.tag) }
                                Button("Delete Tag…") { records.sheet = .deleteTag(use.tag) }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    /// Something is always chosen, so clicking the empty space changes nothing.
    private var section: Binding<RecordsModel.Section?> {
        Binding { records.section } set: { if let section = $0 { records.section = section } }
    }
}
