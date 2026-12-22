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
        case jump(RecordSearch)
        case link(Linking)
        case editLinks
        case editLink(RecordLink)
        case linkNote(NoteLinking)
        case editNotes
        case setFollowUp(FollowUpEntry)
        case log(Logging)
        case editActivity
        case deleteEntry(Interaction)
        case setStance(StanceEntry)
        case editStances
        case deleteStance(Stance)
        case newColumn(ColumnDraft)
        case editColumns(ColumnsModel)
        case filter(FilterEntry)
        case merge(MergeEntry)
        case duplicates(DuplicatesList)
        case importing(ImportModel)
        case exporting(ExportModel)
        case sort
        /// - Parameter: When the backup was made.
        case backedUp(String)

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
            case .jump: "jump"
            case .link: "link"
            case .editLinks: "edit links"
            case .editLink: "edit link"
            case .linkNote: "link note"
            case .editNotes: "edit notes"
            case .setFollowUp: "set follow-up"
            case .log: "log"
            case .editActivity: "edit activity"
            case .deleteEntry: "delete entry"
            case .setStance: "set stance"
            case .editStances: "edit stances"
            case .deleteStance: "delete stance"
            case .newColumn: "new column"
            case .editColumns: "edit columns"
            case .filter: "filter"
            case .merge: "merge"
            case .duplicates: "duplicates"
            case .importing: "import"
            case .exporting: "export"
            case .sort: "sort"
            case .backedUp: "backed up"
            }
        }
    }
}

extension RecordsModel.Sheet {
    /// Lets go of the names that a sheet looks through. Its window can outlast it.
    /// The list of duplicates that it shows, or that it goes back to.
    @MainActor var list: DuplicatesList? {
        switch self {
        case .duplicates(let list): list
        case .merge(let entry): entry.list
        default: nil
        }
    }

    @MainActor func forget() {
        switch self {
        case .jump(let search): search.forget()
        case .link(let linking): linking.forget()
        case .linkNote(let linking): linking.forget()
        case .setFollowUp(let entry): entry.forget()
        case .log(let logging): logging.forget()
        case .setStance(let entry): entry.forget()
        case .newColumn(let draft): draft.forget()
        case .editColumns(let columns): columns.forget()
        case .filter(let entry): entry.forget()
        case .merge(let entry): entry.forget()
        case .duplicates(let list): list.forget()
        case .importing(let model): model.forget()
        case .exporting(let model): model.forget()
        default: break
        }
    }
}

struct SheetView: View {
    let sheet: RecordsModel.Sheet
    let records: RecordsModel

    /// A sheet that's closing leaves a message to the window, or it would take the message down with it.
    var body: some View { content.showsProblems(of: records, if: records.sheet == sheet) }

    @ViewBuilder private var content: some View {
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
        case .jump(let search): JumpView(records: records, search: search)
        case .link(let linking): LinkView(records: records, linking: linking)
        case .editLinks: EditLinksView(records: records)
        case .editLink(let link): EditLinkView(records: records, link: link)
        case .linkNote(let linking): LinkNoteView(records: records, linking: linking)
        case .editNotes: EditNotesView(records: records)
        case .setFollowUp(let entry): SetFollowUpView(records: records, entry: entry)
        case .log(let logging): LogView(records: records, logging: logging)
        case .editActivity: EditActivityView(records: records)
        case .deleteEntry(let entry):
            ConfirmationView(title: "Delete “\(entry.title)”?", action: "Delete Entry") { records.delete(entry) } details: {
                Text("It comes off everyone who was there: \(entry.participants.shortList(limit: 4)).")
            }
        case .setStance(let entry): SetStanceView(records: records, entry: entry)
        case .editStances: EditStancesView(records: records)
        case .deleteStance(let stance):
            ConfirmationView(title: "Delete “\(stance.level.title)” from the history?", action: "Delete Stance") { records.delete(stance) } details: {
                Text(records.effectOfDeleting(stance))
            }
        case .newColumn(let draft): ColumnEditor(records: records, draft: draft)
        case .editColumns(let columns): EditColumnsView(records: records, columns: columns)
        case .filter(let entry): FilterView(records: records, entry: entry)
        case .merge(let entry): MergeView(records: records, entry: entry)
        case .duplicates(let list): DuplicatesView(records: records, list: list)
        case .importing(let model): ImportView(records: records, model: model)
        case .exporting(let model): ExportView(records: records, model: model)
        case .sort: SortView(records: records)
        case .backedUp(let made): BackedUpView(made: made)
        }
    }
}
