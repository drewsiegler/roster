import Foundation

/// How a column's values are stored, read and shown. Every value is text, and a blank one isn't stored at all.
///
/// - Numbers have a point and nothing between the thousands, like `1234.5`.
/// - Dates are days, like `2026-12-19`.
/// - A ticked checkbox is `1`.
/// - A choice is its ID, and several choices are a JSON array of them.
extension CustomField {
    /// What to store for something that was typed. Nil if it's blank.
    ///
    /// - Parameter locale: How numbers are written. Dates and choices are the same everywhere.
    public func value(typed text: String, locale: Locale = .current) throws -> String? {
        switch type {
        case .text, .url:
            return RecordRepository.cleaned(text)
        case .longText:
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        case .number:
            guard let text = RecordRepository.cleaned(text) else { return nil }
            guard let number = TypedNumber.stored(text, locale: locale) else { throw FieldError.notANumber }
            return number
        case .date:
            guard let text = RecordRepository.cleaned(text) else { return nil }
            guard Timestamp.isDay(text) else { throw FieldError.notADate }
            return text
        case .checkbox:
            guard ["", "0", "1"].contains(text) else { throw FieldError.invalidValue }
            return text == "1" ? "1" : nil
        case .choice, .multiChoice:
            guard !text.isEmpty else { return nil }
            let chosen = Self.ids(in: text, type)
            guard let chosen, Set(chosen).isSubset(of: choices.map(\.id)) else { throw FieldError.invalidValue }
            return value(choosing: chosen)
        }
    }

    /// What to store for these choices. Nil for none.
    public func value(choosing ids: some Sequence<String>) -> String? {
        let ids = Set(ids)
        let chosen = choices.map(\.id).filter(ids.contains)
        if chosen.isEmpty { return nil }
        return type == .multiChoice ? RecordRepository.json(chosen) : chosen.first
    }

    /// The choices a record has, in Drew's order. Any that are gone are left out.
    public func choiceIDs(in value: String?) -> [String] {
        guard type.hasChoices, let value, let ids = Self.ids(in: value, type).map(Set.init) else { return [] }
        return choices.map(\.id).filter(ids.contains)
    }

    /// A value on one line, the way a table shows it. Blank if it's empty.
    public func text(_ value: String?, locale: Locale = .current) -> String {
        guard let value else { return "" }
        switch type {
        case .text, .longText, .url:
            return value.contains(where: \.isNewline) ? RecordRepository.cleaned(value) ?? "" : value
        case .number:
            return TypedNumber.shown(value, locale: locale)
        case .date:
            return Timestamp.date(fromDay: value)?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)) ?? value
        case .checkbox:
            return value == "1" ? "✓" : ""
        case .choice, .multiChoice:
            let ids = Set(choiceIDs(in: value))
            return choices.filter { ids.contains($0.id) }.map(\.name).formatted(.list(type: .and, width: .narrow).locale(locale))
        }
    }

    private static func ids(in value: String, _ type: FieldType) -> [String]? {
        type == .multiChoice ? try? JSONDecoder().decode([String].self, from: Data(value.utf8)) : [value]
    }
}

/// Numbers the way a region writes them. It's strict, because a slip must never turn into another number.
enum TypedNumber {
    /// - Returns: Nil unless all of the text is one number, with any separators between the thousands where they belong.
    static func stored(_ text: String, locale: Locale) -> String? {
        let point = locale.decimalSeparator ?? "."
        var text = text.replacing("\u{2212}", with: "-")
        let isNegative = text.hasPrefix("-")
        if isNegative || text.hasPrefix("+") { text.removeFirst() }

        let parts = text.split(separator: point, omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(parts.count), let whole = digits(in: parts[0], locale) else { return nil }
        let typedFraction = parts.count == 2 ? parts[1] : ""
        guard let fraction = plainDigits(typedFraction), !(whole + fraction).isEmpty, (whole + fraction).count <= 30 else { return nil }

        let first = String(whole.drop { $0 == "0" })
        var last = fraction
        while last.hasSuffix("0") { last.removeLast() }
        if first.isEmpty, last.isEmpty { return "0" }
        return (isNegative ? "-" : "") + (first.isEmpty ? "0" : first) + (last.isEmpty ? "" : "." + last)
    }

    /// Nothing goes between the thousands, or 1987 would be 1,987 in a column of years.
    static func shown(_ stored: String, locale: Locale) -> String {
        stored.replacing(".", with: locale.decimalSeparator ?? ".")
    }

    /// The digits before the point. Separators have to be where they belong: 1,234 is fine and 12,34 isn't. India's
    /// 12,34,567 is fine there too.
    private static func digits(in text: String, _ locale: Locale) -> String? {
        if let digits = plainDigits(text) { return digits }
        let groups = tidied(text).components(separatedBy: tidied(locale.groupingSeparator ?? ",")).compactMap(plainDigits)
        let digits = groups.joined()
        guard groups.count > 1, (1...3).contains(groups[0].count),
              digits.count + groups.count - 1 == text.count else { return nil }
        if groups.dropFirst().allSatisfy({ $0.count == 3 }) { return digits }
        var region = Locale.Components(locale: locale)
        region.numberingSystem = Locale.NumberingSystem("latn")
        let written = Decimal(string: digits)?.formatted(.number.locale(Locale(components: region)))
        return written == groups.joined(separator: locale.groupingSeparator ?? ",") ? digits : nil
    }

    /// Spaces and apostrophes come in several kinds, and Drew's keyboard has one of each.
    private static func tidied(_ text: String) -> String {
        String(text.map { $0.isWhitespace ? " " : $0 == "’" ? "'" : $0 })
    }

    /// Nil if there's anything but digits.
    private static func plainDigits(_ text: String) -> String? {
        var digits = ""
        for character in text {
            // ½ is a number, but not a digit.
            guard let value = character.wholeNumberValue, (0...9).contains(value), character.isNumber else { return nil }
            digits += String(value)
        }
        return digits
    }
}
