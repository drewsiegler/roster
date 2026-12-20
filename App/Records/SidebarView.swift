import RosterKit
import SwiftUI

struct SidebarView: View {
    let records: RecordsModel

    var body: some View {
        List(selection: section) {
            Section("Records") {
                ForEach(RecordKind.allCases, id: \.self) { kind in
                    row(.kind(kind), count: records.counts[kind] ?? 0)
                }
            }
            Section("Lists") {
                row(.followUps, count: records.overdueCount)
                    .help(records.overdueCount == 0 ? "None are overdue" : "\(records.overdueCount.formatted()) overdue")
                row(.goingCold)
                row(.recent)
                row(.archive)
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

    /// The tag goes after the badge. The other way around, the list doesn't know what the line is for, and ignores clicks on it.
    private func row(_ section: RecordsModel.Section, count: Int = 0) -> some View {
        Label(section.title, systemImage: section.symbol).badge(count).tag(section)
    }

    /// Something is always chosen, so clicking the empty space changes nothing.
    private var section: Binding<RecordsModel.Section?> {
        Binding { records.section } set: { if let section = $0 { records.section = section } }
    }
}
