import AppKit
import ObjectiveC

/// Applies `keepTypingInsideRoster()` to whatever Drew types in. SwiftUI has no setting for some of it, like finishing
/// a word for you, so this covers its text fields, and any that get added later.
@MainActor
final class QuietTyping: NSObject {
    override init() {
        super.init()
        Self.refuseToLookUp
        // This is sent after every event, so a text field is quiet before the first key is pressed in it.
        NotificationCenter.default.addObserver(
            self, selector: #selector(quietEveryWindow), name: NSApplication.didUpdateNotification, object: nil)
    }

    /// Look Up hands a word to another part of macOS, which can ask the internet about it. A Force Click, a three-finger
    /// tap, Control-Command-D and a menu item all lead there, so this closes it where they meet, for every view.
    private static let refuseToLookUp: Void = {
        let quickLook: @convention(block) (NSTextView, NSEvent) -> Void = { _, _ in }
        NSTextView.replace(#selector(NSTextView.quickLook(with:)), with: quickLook)
        let show: @convention(block) (NSView, NSAttributedString?, NSRange, NSDictionary?, AnyObject?) -> Void = { _, _, _, _, _ in }
        for view in [NSView.self, NSTextView.self] {
            view.replace(#selector(NSView.showDefinition(for:range:options:baselineOriginProvider:)), with: show)
        }

        // A Force Click doesn't use either of those. macOS doesn't make the type of its recognizer public.
        let add = #selector(NSView.addGestureRecognizer(_:))
        guard let forceClick = NSClassFromString("NSImmediateActionGestureRecognizer"),
              let original = class_getMethodImplementation(NSTextView.self, add) else { return }
        typealias Add = @convention(c) (NSView, Selector, NSGestureRecognizer) -> Void
        let addOthers: @convention(block) (NSTextView, NSGestureRecognizer) -> Void = { view, recognizer in
            if !recognizer.isKind(of: forceClick) { unsafeBitCast(original, to: Add.self)(view, add, recognizer) }
        }
        NSTextView.replace(add, with: addOthers)
    }()

    @objc private func quietEveryWindow() {
        for window in NSApp.windows {
            guard let text = window.firstResponder as? NSTextView, !text.isKeptInsideRoster else { continue }
            text.keepTypingInsideRoster()
        }
    }
}

extension NSTextView {
    /// True if nothing has turned any of it back on.
    fileprivate var isKeptInsideRoster: Bool {
        inlinePredictionType == .no && writingToolsBehavior == .none && !isAutomaticSpellingCorrectionEnabled
            && !isContinuousSpellCheckingEnabled && !isGrammarCheckingEnabled && !isAutomaticTextReplacementEnabled
            && !isAutomaticTextCompletionEnabled && !isAutomaticDataDetectionEnabled && !isAutomaticLinkDetectionEnabled
    }

    /// Keeps macOS from sending what's typed to its other parts, or keeping it in files outside Roster.
    func keepTypingInsideRoster() {
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        inlinePredictionType = .no
        writingToolsBehavior = .none
    }
}

extension NSView {
    /// Changes what a method does for every view of this class. SwiftUI's text views can't be subclassed, so this is the
    /// only way to reach them. Does nothing if macOS no longer has the method.
    static func replace(_ selector: Selector, with block: Any) {
        guard let method = class_getInstanceMethod(self, selector) else { return }
        class_replaceMethod(self, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }
}

/// An AppKit text field that keeps what's typed inside Roster.
final class QuietTextFieldCell: NSTextFieldCell {
    override func setUpFieldEditorAttributes(_ text: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(text)
        (text as? NSTextView)?.keepTypingInsideRoster()
        return text
    }
}
