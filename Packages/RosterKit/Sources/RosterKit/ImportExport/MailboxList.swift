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
            let bare = (address ?? phrase).trimmingCharacters(in: .whitespaces)
            guard HeadingRow.isEmail(bare) else { return }
            found.append(.init(name: name(address == nil ? comment : phrase), address: bare))
        }

        var characters = text.makeIterator()
        while let character = characters.next() {
            if isQuoted {
                switch character {
                case "\"": isQuoted = false
                case "\\": if let next = characters.next() { phrase.append(next) }
                default: phrase.append(character)
                }
            } else if depth > 0 {
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
                if depth > 0 { comment.append(character) }
            } else if isInBrackets {
                if character == ">" { isInBrackets = false } else { address?.append(character) }
            } else {
                switch character {
                case "\"": isQuoted = true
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
