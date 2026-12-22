import RosterKit
import SwiftUI

/// People, before there are any: where a new Roster starts.
struct FirstPeopleView: View {
    let records: RecordsModel
    @Environment(AppModel.self) private var app: AppModel?

    var body: some View {
        ContentUnavailableView {
            Label("No people yet", systemImage: RecordKind.person.symbol)
        } description: {
            Text("Add people one at a time, or bring them in from a spreadsheet or your contacts.")
        } actions: {
            VStack(spacing: 14) {
                HStack {
                    Button("New Person") { records.newRecord(.person) }.buttonStyle(.borderedProminent)
                    Button("Import CSV…") { Task { await app?.importByAsking() } }
                    Button("Import vCards…") { Task { await app?.importCardsByAsking() } }
                }
                // The spaces after ⌘K don't break, so its line stays whole.
                Text("⌘N adds a record. ⌘L logs a call or a meeting. ⌘K\u{A0}finds\u{A0}anyone.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Says what goes in a list with nothing in it, and how to add it.
struct EmptyListView: View {
    let section: RecordsModel.Section
    /// Who shows up in Going Cold.
    var coldRule = ""

    var body: some View {
        ContentUnavailableView(title, systemImage: section.symbol, description: Text(explanation))
    }

    private var title: String {
        switch section {
        case .kind(let kind): "No \(kind.plural.lowercased()) yet"
        case .followUps: "Nothing to follow up on"
        case .goingCold: "Nobody is going cold"
        case .recent: "Nothing touched lately"
        case .archive: "The Archive is empty"
        case .tag: "No records have this tag"
        case .spectrum: "Nobody here yet"
        }
    }

    private var explanation: String {
        switch section {
        case .kind(let kind):
            "\(kind.whatGoesHere) Press ⌘N to add one, or ⌘K to find any record."
        case .followUps:
            "Follow-ups that are overdue, or due in the next week, show up here. To add one, select a record and choose Set Follow-up… from the Records menu."
        case .goingCold:
            "\(coldRule) You can change that in Roster → Settings → Lists."
        case .recent:
            "Records that were changed or contacted in the last \(RecordsModel.recentDays) days show up here."
        case .archive:
            "Archived records wait here, out of your other lists. To put one here, select it and choose Archive from the Records menu."
        case .tag:
            "To use it, select records in another list and choose Add Tags… from the Records menu."
        case .spectrum:
            "People and orgs show up here once they have a stance on this issue or a link to it. Select one in its own list, then choose Set Stance… from the Records menu."
        }
    }
}

private extension RecordKind {
    var whatGoesHere: String {
        switch self {
        case .person: "The people you know and work with go here."
        case .org: "Groups, agencies and businesses go here."
        case .campaign: "What you’re organizing toward goes here, like a rent cap or a new bus line."
        case .event: "Meetings, hearings and actions go here."
        case .place: "Districts, neighborhoods and cities go here."
        case .issue: "What people take sides on goes here, so you can see who’s for it and who’s against it."
        }
    }
}
