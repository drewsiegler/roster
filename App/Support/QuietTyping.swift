import AppKit

extension NSTextView {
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
