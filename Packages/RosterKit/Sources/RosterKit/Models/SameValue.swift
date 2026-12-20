/// Tells whether two values say the same thing, however they're written.
enum SameValue {
    /// The same for values that are the same.
    static func key(_ value: String, of field: RecordField?) -> String {
        switch field {
        case .email: value.lowercased()
        case .phone: phone(value) ?? value.readsAs
        case .website: website(value)
        case .address: value.readsAs
        default: value
        }
    }

    /// A phone number's digits, without the 1 in front that only some people write. Nil if there are too few to call.
    static func phone(_ value: String) -> String? {
        let digits = value.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }.map(String.init).joined()
        if digits.count < 7 { return nil }
        return digits.count == 11 && digits.hasPrefix("1") ? String(digits.dropFirst()) : digits
    }

    private static func website(_ value: String) -> String {
        var value = value[...]
        if let scheme = value.range(of: "://") { value = value[scheme.upperBound...] }
        if value.lowercased().hasPrefix("www.") { value = value.dropFirst(4) }
        while value.hasSuffix("/") { value.removeLast() }
        let host = value.prefix { $0 != "/" }
        return host.lowercased() + value.dropFirst(host.count)
    }
}
