import AppKit
import RosterKit
import SwiftUI

/// Puts `RecordTableController`'s table in a SwiftUI view.
struct RecordTable: NSViewRepresentable {
    let records: RecordsModel
    @Environment(AppModel.self) private var model: AppModel?

    func makeCoordinator() -> RecordTableController { RecordTableController() }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.records = records
        context.coordinator.protection = model?.protection
        return context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        guard let section = records.rowsSection else { return }
        let controller = context.coordinator
        // While a new list loads, the rows and the columns would be from different lists.
        guard section == records.section else { return }
        controller.update(.init(
            rows: records.rows, section: section, query: records.rowsQuery, columns: records.layout.columns, sort: records.sort,
            selection: records.selection, levels: records.levels, fields: records.fields, values: records.values,
            issues: records.issues, stances: records.stanceLevels))
        // Not during a SwiftUI update, because it moves the keyboard and changes the model.
        if records.recordToName != nil { Task { controller.nameNewRecord() } }
        if records.columnToReveal != nil { Task { controller.revealNewColumn() } }
    }

    static func dismantleNSView(_ view: NSScrollView, coordinator: RecordTableController) { coordinator.close() }
}
