import RosterKit
import SwiftUI

extension RecordsModel {
    /// A question the window asks. Each one is a sheet and not an alert, because alerts can show up in a screen share
    /// for a moment before Roster hides them, and these have names in them.
    enum Sheet: Identifiable, Equatable {
        case newRecord
        case renameTag(Tag)
        case deleteTag(Tag)
        /// - Parameter name: The record's, if there's only one.
        case deleteForever(ids: [String], name: String?, DeletionSummary)
        case addTags(ids: [String])
        case setEngagement(ids: [String], RecordKind)
        case setStatus(ids: [String])
        case setDates(id: String)
        case editLink(RecordLink)

        var id: String {
            switch self {
            case .newRecord: "new record"
            case .renameTag: "rename tag"
            case .deleteTag: "delete tag"
            case .deleteForever: "delete forever"
            case .addTags: "add tags"
            case .setEngagement: "set engagement"
            case .setStatus: "set status"
            case .setDates: "set dates"
            case .editLink: "edit link"
            }
        }
    }
}

struct SheetView: View {
    let sheet: RecordsModel.Sheet
    let records: RecordsModel

    var body: some View {
        switch sheet {
        case .newRecord: KindPickerView(records: records)
        case .renameTag(let tag): RenameTagView(records: records, tag: tag)
        case .deleteTag(let tag):
            ConfirmationView(title: "Delete the tag “\(tag.name)”?", action: "Delete Tag") { records.deleteTag(tag.id) } details: {
                Text("It comes off every record that has it. The records stay.")
            }
        case .deleteForever(let ids, let name, let summary):
            ConfirmationView(title: summary.question(name: name), action: "Delete Forever") { records.deleteForever(ids) } details: {
                DeletionDetails(summary: summary)
            }
        case .addTags(let ids): AddTagsView(records: records, ids: ids)
        case .setEngagement(let ids, let kind): SetEngagementView(records: records, ids: ids, kind: kind)
        case .setStatus(let ids): SetStatusView(records: records, ids: ids)
        case .setDates(let id):
            if let record = records.detail?.row, record.id == id { SetDatesView(records: records, record: record) }
        case .editLink(let link): EditLinkView(records: records, link: link)
        }
    }
}
