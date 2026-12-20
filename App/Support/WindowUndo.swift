import AppKit
import SwiftUI

/// Gives the model its window's undo. Put it behind everything in the window: if a list did this, undo would stop working
/// wherever that list isn't showing.
struct WindowUndo: NSViewRepresentable {
    let records: RecordsModel

    func makeNSView(context: Context) -> NSView { ReportingView(records: records) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class ReportingView: NSView {
        weak var records: RecordsModel?

        init(records: RecordsModel) {
            self.records = records
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used from a nib") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, let records, !records.isClosed { records.undoManager = window.undoManager }
        }
    }
}
