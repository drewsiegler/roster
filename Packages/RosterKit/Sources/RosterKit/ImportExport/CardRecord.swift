/// What one contact card becomes, as SPEC §7 maps it. A company's card becomes an org.
enum CardRecord {
    /// Google's own groups, which every contact can be in.
    private static let ownGroups: Set<String> = ["mycontacts", "starred"]

    static func record(_ properties: [CardProperty], orgLabel: LinkLabel?) -> ImportedRecord {
        func all(_ name: String) -> [CardProperty] { properties.filter { $0.name == name } }
        func first(_ name: String) -> CardProperty? { properties.first { $0.name == name } }
        let fullName = first("FN").flatMap { RecordRepository.cleaned($0.value) }
        // Family, given, additional, prefixes, suffixes. Each can be a list.
        let parts = first("N")?.rawComponents.map { RecordRepository.cleaned(CardProperty.list($0).joined(separator: " ")) ?? "" } ?? []
        func part(_ index: Int) -> String { index < parts.count ? parts[index] : "" }
        let orgs = distinct(all("ORG").compactMap { $0.components.first.flatMap(RecordRepository.cleaned) }) { $0.readsAs }
        let title = first("TITLE").flatMap { RecordRepository.cleaned($0.value) }

        let emails = distinct(preferredFirst(all("EMAIL")).compactMap { RecordRepository.cleaned($0.value) }) { $0.lowercased() }
        let phones = distinct(preferredFirst(all("TEL")).compactMap { phone($0.value) }) { $0 }
        let websites = distinct(preferredFirst(all("URL")).compactMap { RecordRepository.cleaned($0.value) }) { $0 }
        let addresses = distinct(preferredFirst(all("ADR")).compactMap(address)) { $0.readsAs }

        let kindText = first("KIND")?.value.lowercased(), showAs = first("X-ABSHOWAS")?.value.uppercased()
        let hasPersonName = !part(0).isEmpty || !part(1).isEmpty
        let isCompany = kindText == "org" || kindText == "organization" || showAs == "COMPANY"
            || (!hasPersonName && !orgs.isEmpty && (fullName == nil || fullName?.readsAs == orgs.first?.readsAs))

        var record = ImportedRecord(kind: isCompany ? .org : .person, name: "")
        let partsName = RecordRepository.cleaned([part(3), part(1), part(2), part(0), part(4)].filter { !$0.isEmpty }.joined(separator: " "))
        // Contacts can show a card as a company with a person's name on it too, so a company's name comes first.
        record.name = (isCompany ? orgs.first ?? fullName : fullName ?? partsName) ?? emails.first ?? ""
        if !isCompany, !part(0).isEmpty, !part(1).isEmpty { record.values[.field(.sortName)] = "\(part(0)), \(part(1))" }

        for (field, values) in [(RecordField.email, emails), (.phone, phones), (.website, websites), (.address, addresses)] {
            guard let value = values.first else { continue }
            record.values[.field(field)] = value
        }
        record.extraContacts = [(RecordField.email, emails), (.phone, phones), (.website, websites), (.address, addresses)]
            .flatMap { field, values in values.dropFirst().map { ImportedRecord.Contact(field: field, value: $0) } }

        record.tags = distinct(all("CATEGORIES").flatMap { CardProperty.list($0.text[...]) }.compactMap(RecordRepository.cleaned)) { $0.lowercased() }
            .filter { !ownGroups.contains($0.lowercased()) }
        record.notes = all("NOTE").map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if isCompany {
            let contact = hasPersonName && partsName?.readsAs != record.name.readsAs ? partsName : nil
            let lines = [contact.map { "Contact: \($0)" }, title.map { "Title: \($0)" }].compactMap(\.self)
            if !lines.isEmpty { record.notes.append(lines.joined(separator: "\n")) }
        }

        if !isCompany {
            if let orgLabel {
                record.links = orgs.enumerated().map { index, name in .init(name: name, kind: .org, label: orgLabel, role: index == 0 ? title : nil) }
            }
            // With no way to link them, or no company to link, they go in the notes so nothing is lost.
            let lines = (orgLabel == nil ? orgs.map { "Company: \($0)" } : []) + (orgLabel == nil || orgs.isEmpty ? [title].compactMap(\.self).map { "Title: \($0)" } : [])
            if !lines.isEmpty { record.notes.append(lines.joined(separator: "\n")) }
        }
        return record
    }

    /// The preferred one first, then the rest in the card's order.
    private static func preferredFirst(_ properties: [CardProperty]) -> [CardProperty] {
        properties.enumerated().sorted { ($0.element.preference, $0.offset) < ($1.element.preference, $1.offset) }.map(\.element)
    }

    private static func distinct<Key: Hashable>(_ values: [String], by key: (String) -> Key) -> [String] {
        var seen: Set<Key> = []
        return values.filter { seen.insert(key($0)).inserted }
    }

    /// Without the `tel:` that version 4.0 puts in front.
    private static func phone(_ text: String) -> String? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.lowercased().hasPrefix("tel:") { text = String(text.dropFirst(4)) }
        return RecordRepository.cleaned(text.replacing(";ext=", with: " ext. "))
    }

    /// Box, extended, street, city, region, postal code, country, on one line.
    private static func address(_ property: CardProperty) -> String? {
        let parts = property.components
        func lines(_ index: Int) -> [String] {
            index < parts.count ? parts[index].split(whereSeparator: \.isNewline).compactMap { RecordRepository.cleaned(String($0)) } : []
        }
        let region = (lines(4) + lines(5)).joined(separator: " ")
        return RecordRepository.cleaned((lines(0) + lines(1) + lines(2) + lines(3) + [region] + lines(6)).filter { !$0.isEmpty }.joined(separator: ", "))
    }
}
