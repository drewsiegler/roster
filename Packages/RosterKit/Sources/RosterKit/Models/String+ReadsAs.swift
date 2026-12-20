import Foundation

extension String {
    /// The same for names that Drew couldn't tell apart: it ignores case, accents and extra spaces.
    var readsAs: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
