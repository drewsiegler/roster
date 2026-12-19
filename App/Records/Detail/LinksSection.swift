import RosterKit
import SwiftUI

/// What the open record is linked to. Clicking a link opens the record at the other end.
struct LinksSection: View {
    let records: RecordsModel
    /// The groups that show everything.
    @State private var whole: Set<LinkLabel> = []
    @State private var isPastShowing = false
    @State private var isPastWhole = false

    /// More than this would make the column slow to open.
    private static let limit = 20

    var body: some View {
        let groups = LinkGroups(records.links), names = LinkNames(records.links)
        Section {
            if records.links.isEmpty { Text("No links yet.").foregroundStyle(.secondary) }
            ForEach(groups.current) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.label.text).font(.callout).foregroundStyle(.secondary)
                    rows(group.links, names, isWhole: whole.contains(group.label)) { whole.insert(group.label) }
                }
            }
            if !groups.past.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    // Only the triangle of a DisclosureGroup can be clicked, and it's small.
                    Button { isPastShowing.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right").imageScale(.small).rotationEffect(.degrees(isPastShowing ? 90 : 0)).frame(width: 18)
                            Text("Past (\(groups.past.count.formatted()))").font(.callout)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Past (\(groups.past.count.formatted()))")
                    .accessibilityValue(isPastShowing ? "Showing" : "Hidden")
                    if isPastShowing { rows(groups.past, names, isWhole: isPastWhole) { isPastWhole = true } }
                }
            }
        } header: {
            HStack {
                Text("Links")
                Spacer()
                Button("Link", systemImage: "plus") { records.askToLink() }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        }
    }

    @ViewBuilder private func rows(_ links: [RecordLink], _ names: LinkNames, isWhole: Bool, showAll: @escaping () -> Void) -> some View {
        ForEach(isWhole ? links : Array(links.prefix(Self.limit))) { LinkRow(records: records, link: $0, names: names) }
        if !isWhole, links.count > Self.limit {
            Button("Show All \(links.count.formatted())", action: showAll).buttonStyle(.link)
        }
    }
}

private struct LinkRow: View {
    let records: RecordsModel
    let link: RecordLink
    let names: LinkNames

    var body: some View {
        Button { records.open(link.other.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: link.other.kind.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(link.title)
                    if let caption = link.caption(in: names) { Text(caption).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if link.other.isArchived { Text("Archived").font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .contextMenu {
            Button("Open") { records.open(link.other.id) }
            Button("Edit Link…") { records.sheet = .editLink(link) }
            Button("Remove Link") { records.removeLinks([link.id]) }
        }
    }
}
