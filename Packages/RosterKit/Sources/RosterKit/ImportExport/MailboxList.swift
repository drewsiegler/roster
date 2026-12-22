import Foundation

/// The people in an email's From, To or Cc, like `"Example, Jordan" <jordan@example.org>, sam@example.org`.
enum MailboxList {
    /// Leaves out anything without an address, like "undisclosed-recipients".
    static func mailboxes(in text: String) -> [EmailHeaders.Mailbox] {
        var found: [EmailHeaders.Mailbox] = []
        /// What's outside the brackets, in them, and in parentheses.
        var phrase = "", address: String?, comment = ""
        var isQuoted = false, isInBrackets = false, depth = 0

        func finish() {
            defer { (phrase, address, comment) = ("", nil, "") }
            // A hidden character would make the address look right and never match.
            let bare = String(String.UnicodeScalarView((address ?? phrase).unicodeScalars.filter { ![.control, .format].contains($0.properties.generalCategory) }))
                .trimmingCharacters(in: .whitespaces)
            guard HeadingRow.isEmail(bare) else { return }
            found.append(.init(name: name(address == nil ? comment : phrase), address: bare))
        }

        var rest = text[...]
        while let character = rest.popFirst() {
            if isQuoted {
                switch character {
                case "\"": isQuoted = false
                case "\\": if let next = rest.popFirst() { phrase.append(next) }
                default: phrase.append(character)
                }
            } else if depth > 0 {
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
                if depth > 0 { comment.append(character) }
            } else if isInBrackets {
                if character == ">" { isInBrackets = false } else { address?.append(character) }
            } else {
                switch character {
                // One that never closes isn't a quote. Otherwise everyone after it would be part of a name.
                case "\"": isQuoted = rest.contains("\"")
                // An encoded name can have a comma in it.
                case "=" where rest.first == "?":
                    let word = rest.prefixMatch(of: /\?[^?\s]+\?[BbQq]\?[^?]*\?=/)?.output ?? ""
                    phrase += "=" + word
                    rest = rest.dropFirst(word.count)
                case "(": depth = 1
                case "<": (isInBrackets, address) = (true, "")
                case ",", ";": finish()
                // The name of a group of people, which comes before them.
                case ":": phrase = ""
                default: phrase.append(character)
                }
            }
        }
        finish()
        return found
    }

    /// Nil if there's none, or it's only an address again.
    private static func name(_ text: String) -> String? {
        var name = EmailHeaders.cleaned(EncodedText.decodingWords(in: text))
        if name.count > 1, name.first == "'", name.last == "'" { name = String(name.dropFirst().dropLast()) }
        return name.isEmpty || HeadingRow.isEmail(name) ? nil : name
    }
}
