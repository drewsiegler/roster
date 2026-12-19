import AppKit
import RosterKit
import SwiftUI

/// Puts `RecordTableController`'s table in a SwiftUI view.
struct RecordTable: NSViewRepresentable {
    let records: RecordsModel

    func makeCoordinator() -> RecordTableController { RecordTableController() }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.onSelect = { [weak records] in records?.selection = $0 }
        return context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        guard let section = records.rowsSection else { return }
        context.coordinator.update(rows: records.rows, section: section, selection: records.selection, levels: records.levels)
    }
}
