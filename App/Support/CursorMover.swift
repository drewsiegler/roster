import AppKit
import SwiftUI

/// Moves the cursor to the next field of a window, the way Tab does. Put `reader` behind the window's content.
@MainActor
final class CursorMover {
    private weak var view: NSView?

    /// Not until the key that asked for it is done, because a text field takes the cursor back after Return.
    func next() {
        Task {
            guard let window = view?.window else { return }
            // While Drew types in a field, the cursor is in an editor that's on top of it.
            let editor = window.firstResponder as? NSTextView
            if let current = editor?.isFieldEditor == true ? editor?.delegate as? NSView : window.firstResponder as? NSView {
                window.selectKeyView(following: current)
            }
        }
    }

    var reader: some View { Reader(mover: self) }

    private struct Reader: NSViewRepresentable {
        let mover: CursorMover

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            mover.view = view
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}
    }
}
