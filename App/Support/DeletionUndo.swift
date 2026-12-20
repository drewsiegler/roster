import AppKit

/// Makes deleting something to undo by itself, everywhere Drew types.
///
/// On its own, macOS treats deleting what was just typed as having typed less. Undo then takes away the rest of it, and
/// what was deleted can't be brought back.
@MainActor
enum DeletionUndo {
    /// Where the last change was, and whether it deleted something.
    private static weak var view: NSTextView?
    private static var wasDeleting = false

    /// Every change Drew makes to text goes through this method first, and it's also where macOS adds to the undo step.
    /// SwiftUI's text views can't be subclassed, so it's replaced for all of them.
    static let keepSeparate: Void = {
        let change = #selector(NSTextView.shouldChangeText(inRanges:replacementStrings:))
        guard let original = class_getMethodImplementation(NSTextView.self, change) else { return }
        typealias Change = @convention(c) (NSTextView, Selector, NSArray, NSArray?) -> Bool
        let separate: @convention(block) (NSTextView, NSArray, NSArray?) -> Bool = { view, ranges, strings in
            willChange(view, to: strings as? [String])
            return unsafeBitCast(original, to: Change.self)(view, change, ranges, strings)
        }
        NSTextView.replace(change, with: separate)
    }()

    /// Going from typing to deleting starts a new step, and so does going back. A run of either one stays together.
    ///
    /// - Parameter strings: What goes in. Nil if only the look of the text changes.
    private static func willChange(_ changing: NSTextView, to strings: [String]?) {
        // An accent or a character that takes several keys isn't finished yet.
        guard let strings, !changing.hasMarkedText() else { return }
        if changing.undoManager?.isUndoing == true || changing.undoManager?.isRedoing == true {
            view = nil
            return
        }
        let isDeleting = strings.allSatisfy(\.isEmpty)
        if changing !== view || isDeleting != wasDeleting { changing.breakUndoCoalescing() }
        view = changing
        wasDeleting = isDeleting
    }
}
