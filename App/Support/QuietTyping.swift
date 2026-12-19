import AppKit

/// Applies `keepTypingInsideRoster()` to whatever Drew types in. SwiftUI has no setting for some of it, like finishing
/// a word for you, so this covers its text fields, and any that get added later.
@MainActor
final class QuietTyping: NSObject {
    override init() {
        super.init()
        // This is sent after every event, so a text field is quiet before the first key is pressed in it.
        NotificationCenter.default.addObserver(
            self, selector: #selector(quietEveryWindow), name: NSApplication.didUpdateNotification, object: nil)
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
