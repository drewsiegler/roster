import Foundation

/// Guesses what a column is from its heading, or else from what's in it.
struct ImportGuess {
    let kind: RecordKind
    let fields: [CustomField]
    let types: [LinkType]
    let headings: [String]
    let locale: Locale
    let dates: ImportedDate

    private enum Guess {
        case target(ImportTarget)
        /// A name for an org, and an org for anyone else.
        case org(BuiltInLinkType)
    }

    func target(_ index: Int, values: [String]) -> ImportTarget {
        let heading = headings[index], words = Self.words(heading)
        if let field = fields.first(where: { $0.kind == kind && $0.name.readsAs == heading.readsAs }) { return .custom(field.id) }
        if Self.isGooglesLabel(heading, words) { return .ignore }
        // Google lists an address both whole and in parts.
        if Self.googleAddressParts.contains(words), headings.contains(where: { Self.words($0) == "address formatted" }) { return .ignore }
        if [kind.rawValue, kind.rawValue + " name"].contains(words) || (words == "title" && [.event, .campaign, .issue].contains(kind)) {
            return .field(.name)
        }
        if let guess = Self.phrases[words], let target = fitted(guess) { return target }
        if RecordRepository.cleaned(heading) == nil, let field = Self.contact(in: values), let target = fitted(.target(.field(field))) { return target }
        return Self.type(of: values, locale: locale, dates: dates).map { .newColumn($0) } ?? .ignore
    }

    /// Nil if it doesn't apply to this kind of record.
    private func fitted(_ guess: Guess) -> ImportTarget? {
        switch guess {
        case .org where kind == .org:
            return .field(.name)
        case .org(let builtIn):
            guard kind == .person, let type = types.first(where: { $0.id == builtIn.id && !$0.isHidden }) else { return nil }
            return .linked(.org, type.label(isForward: true))
        case .target(.field(let field)):
            let applies = RecordField.fields(for: kind).contains(field) && field.style(for: kind) != .readOnly
            return applies ? .field(field) : nil
        case .target(let target):
            return target
        }
    }

    /// Whether it's a heading Roster knows.
    static func isKnown(_ heading: String) -> Bool { phrases[words(heading)] != nil }

    /// Lowercase words, without accents, punctuation or numbers on their own: "E-mail 1 - Value" is "e mail value".
    static func words(_ heading: String) -> String {
        let folded = heading.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.split { !$0.isLetter && !$0.isNumber }.filter { !$0.allSatisfy(\.isNumber) }.joined(separator: " ")
    }

    /// "Phone 1 - Type" only says which kind of phone it is. Any other type, like "Housing Type", is about the person.
    private static func isGooglesLabel(_ heading: String, _ words: String) -> Bool {
        guard let ending = [" type", " label"].first(where: words.hasSuffix) else { return false }
        let rest = String(words.dropLast(ending.count))
        return ["email", "e mail", "phone", "address", "website", "im"].contains(rest)
            || (heading.contains(where: \.isNumber) && ["event", "relation", "custom field", "organization", "external id", "calendar link", "jot"].contains(rest))
    }

    private static let googleAddressParts: Set<String> = [
        "address street", "address city", "address po box", "address region", "address postal code", "address country",
        "address extended address", "address country code",
    ]

    private static let phrases: [String: Guess] = {
        var table: [String: Guess] = [:]
        func add(_ target: ImportTarget, _ words: String...) { for word in words { table[word] = .target(target) } }
        add(.field(.name), "name", "full name", "display name", "contact name", "contact")
        add(.firstName, "first name", "firstname", "given name", "first", "fname", "forename")
        add(.lastName, "last name", "lastname", "surname", "family name", "last", "lname")
        add(.field(.email), "email", "e mail", "email address", "e mail address", "email value", "e mail value", "primary email",
            "work email", "home email", "personal email", "other email")
        add(.field(.phone), "phone", "phone number", "phone value", "mobile", "mobile phone", "mobile number", "cell", "cell phone",
            "telephone", "home phone", "work phone", "business phone", "primary phone", "other phone")
        add(.field(.website), "website", "web site", "website value", "url", "web", "homepage", "home page", "web page", "site")
        add(.field(.address), "address", "address formatted", "street address", "mailing address", "home address", "full address",
            "street", "address line", "city", "state", "zip", "zip code", "postal code", "postcode", "country")
        add(.field(.pronouns), "pronouns", "pronoun")
        add(.tags, "tags", "tag", "labels", "groups", "group membership", "categories")
        add(.notes, "notes", "note", "comments", "comment", "description", "bio")
        add(.field(.category), "category", "type")
        add(.field(.status), "status")
        add(.field(.engagement), "engagement", "engagement level", "level", "ladder")
        add(.field(.startsAt), "start", "starts", "start date", "start time", "starts at", "date", "begins", "when")
        add(.field(.endsAt), "end", "ends", "end date", "end time", "ends at")
        add(.field(.followUpOn), "follow up", "follow up date", "follow up on", "next contact")
        add(.field(.followUpNote), "follow up note", "next step")
        add(.field(.sortName), "sort name", "file as")
        add(.role, "title", "job title", "role", "position", "organization title")
        for word in ["company", "company name", "employer", "organization name", "workplace"] { table[word] = .org(.worksAt) }
        for word in ["organization", "org", "org name", "union", "affiliation", "member of", "chapter"] { table[word] = .org(.memberOf) }
        return table
    }()

    // MARK: From what's in it

    /// What a column with no heading is, if everything in it is an email, a phone number or a web address.
    private static func contact(in values: [String]) -> RecordField? {
        let values = values.filter { !$0.isEmpty }
        guard !values.isEmpty else { return nil }
        if values.allSatisfy(HeadingRow.isEmail) { return .email }
        if values.allSatisfy(HeadingRow.isPhone) { return .phone }
        return values.allSatisfy(isURL) ? .website : nil
    }

    /// Whether most of them could be names: words, with no numbers in them.
    static func areWords(_ values: [String]) -> Bool {
        let values = values.filter { !$0.isEmpty }
        return 2 * values.count { $0.contains(where: \.isLetter) && !$0.contains(where: \.isNumber) } > values.count
    }

    /// What a new column for these values would be. Nil if there aren't any.
    static func type(of values: [String], locale: Locale, dates: ImportedDate) -> FieldType? {
        let values = values.filter { !$0.isEmpty }
        guard !values.isEmpty else { return nil }
        if values.allSatisfy({ checkboxWords.keys.contains($0.lowercased()) }) { return .checkbox }
        // Reading a date is slow, so with many values it's some of them from all over the file.
        let step = max(1, values.count / 200)
        if stride(from: 0, to: values.count, by: step).allSatisfy({ dates.day(from: values[$0]) != nil }) { return .date }
        if values.allSatisfy({ isNumber($0, locale) }) { return .number }
        if values.allSatisfy(isURL) { return .url }
        if values.contains(where: { $0.contains(where: \.isNewline) || $0.count > 200 }) { return .longText }
        if values.contains(where: { $0.contains(";") }), isFewChoices(values.flatMap(choiceNames)) { return .multiChoice }
        return isFewChoices(values) ? .choice : .text
    }

    /// What a checkbox column takes, and whether each one ticks it.
    static let checkboxWords = [
        "yes": true, "y": true, "true": true, "x": true, "✓": true, "✔": true, "checked": true,
        "no": false, "n": false, "false": false, "unchecked": false,
    ]

    /// Choices are separated by semicolons, or else by commas.
    static func choiceNames(in text: String) -> [String] {
        text.split(separator: text.contains(";") ? ";" : ",").compactMap { RecordRepository.cleaned(String($0)) }
    }

    /// A few values, each used at least twice on average, and short enough for a pop-up menu.
    private static func isFewChoices(_ items: [String]) -> Bool {
        let distinct = Set(items.map(\.readsAs)).count
        return distinct <= 10 && items.count >= 2 * distinct && items.allSatisfy { $0.count <= 40 }
    }

    /// A zero in front, like a ZIP code or a precinct, would be lost, and a plus is a phone number.
    private static func isNumber(_ text: String, _ locale: Locale) -> Bool {
        let leadingZero = text.count > 1 && text.first == "0" && text.dropFirst().first?.isNumber == true
        return !leadingZero && !text.hasPrefix("+") && TypedNumber.stored(text, locale: locale) != nil
    }

    static func isURL(_ text: String) -> Bool {
        let lower = text.lowercased()
        return !text.contains(where: \.isWhitespace) && ["http://", "https://", "www."].contains { lower.hasPrefix($0) }
    }
}
