import RosterKit
import SwiftUI

extension RecordsModel {
    /// A question the window asks. Each one is a sheet and not an alert, because alerts can show up in a screen share
    /// for a moment before Roster hides them, and these have names in them.
    enum Sheet: Identifiable, Equatable {
        case newRecord
        case renameTag(Tag)
        case deleteTag(Tag)

        var id: String {
            switch self {
            case .newRecord: "new record"
            case .renameTag: "rename tag"
            case .deleteTag: "delete tag"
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
        }
    }
}
