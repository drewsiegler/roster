import AppKit

/// Applies `keepTypingInsideRoster()` to whatever Drew types in. SwiftUI has no setting for some of it, like finishing
/// a word for you, so this covers its text fields, and any that get added later.
@MainActor
final class QuietTyping: NSObject {
    private var clickMonitor: Any?

    override init() {
        super.init()
        // This is sent after every event, so a text field is quiet before the first key is pressed in it.
        NotificationCenter.default.addObserver(
            self, selector: #selector(quietEveryWindow), name: NSApplication.didUpdateNotification, object: nil)
        // The click that brings Drew to some text can be a Force Click, so that text has to be quiet before it gets there.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, NSEvent.EventTypeMask(type: .quickLook)]) { event in
            // A three-finger tap. Like a Force Click, it would look a word up.
            if event.type == .quickLook { return nil }
            MainActor.assumeIsolated {
                if let window = event.window { Self.quiet(under: event.locationInWindow, in: window) }
            }
            return event
        }
    }

    /// Quiets the text at a point in a window.
    static func quiet(under point: NSPoint, in window: NSWindow) {
        guard let content = window.contentView, let clicked = content.hitTest(content.superview?.convert(point, from: nil) ?? point) else { return }
        sequence(first: clicked, next: \.superview).lazy.compactMap { $0 as? NSTextView }.first?.keepTypingInsideRoster()
    }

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
            && !gestureRecognizers.contains { $0.isEnabled && Self.looksWordsUp($0) }
    }

    /// What a Force Click on a word goes through. macOS doesn't make the type public.
    private static func looksWordsUp(_ recognizer: NSGestureRecognizer) -> Bool {
        NSClassFromString("NSImmediateActionGestureRecognizer").map(recognizer.isKind) ?? false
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
        for recognizer in gestureRecognizers where Self.looksWordsUp(recognizer) { recognizer.isEnabled = false }
    }
}
