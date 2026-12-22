import Foundation

/// The links Roster opens in other apps when Drew asks. Each holds one address and nothing else: no name, subject or text.
public enum OutsideLink {
    /// Starts an email.
    ///
    /// - Returns: Nil if it isn't a single email address, so a subject or a second person can't slip in.
    public static func email(to address: String) -> URL? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // What email apps allow without quotes. Letters can be from any alphabet.
        let pattern = /([\p{L}\p{M}\p{N}.!#$%&'*+\/=?^_`{|}~\-]+)@((?:[\p{L}\p{M}\p{N}\-]+\.)+[\p{L}\p{M}\p{N}\-]+)/
        guard let match = address.wholeMatch(of: pattern) else { return nil }
        return URL(string: "mailto:" + encoded(String(match.1), except: ".-_") + "@" + encoded(String(match.2), except: ".-"))
    }

    /// Looks an address up in Apple Maps.
    ///
    /// It's never `https://maps.apple.com`, because that can open in a browser and send the address to a website.
    /// - Returns: Nil if there's no address.
    public static func map(of address: String) -> URL? {
        let commas = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ","))
        let lines = address.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: commas) }.filter { !$0.isEmpty }
        return lines.isEmpty ? nil : URL(string: "maps://?q=" + encoded(lines.joined(separator: ", ")))
    }

    /// With everything but plain letters and digits encoded, so nothing in it means anything in a link.
    private static func encoded(_ text: String, except others: String = "") -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" + others)
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}
