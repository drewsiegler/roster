/// What a column of a spreadsheet becomes.
public enum ImportTarget: Hashable, Sendable {
    case ignore
    /// One of Roster's own fields. Several address columns are joined. A second email, phone or website goes under
    /// "Other contact info" in the notes, and a second of anything else goes in the notes with its heading.
    case field(RecordField)
    case notes
    case firstName, lastName
    /// One of Drew's columns, by ID.
    case custom(String)
    /// A new column of Drew's, named after the heading.
    case newColumn(FieldType)
    /// Names with commas or semicolons between them.
    case tags
    /// Records of that kind, found by name or made, with semicolons between the names.
    case linked(RecordKind, LinkLabel)
    /// The role in the records that the first linked column names.
    case role
}

/// A spreadsheet's columns, and what each one becomes.
public struct ImportColumns: Equatable, Sendable {
    public var kind: RecordKind
    public var headings: [String]
    public var targets: [ImportTarget]

    public init(kind: RecordKind, headings: [String], targets: [ImportTarget]) {
        self.kind = kind
        self.headings = headings
        self.targets = targets
    }

    /// What each column is called, with a name for one that has no heading.
    var names: [String] {
        headings.enumerated().map { index, heading in RecordRepository.cleaned(heading) ?? "Column \(index + 1)" }
    }

    /// The new columns, in the file's order. Their choices and final names come from the preview.
    public var newColumns: [ImportPreview.NewColumn] {
        var columns: [ImportPreview.NewColumn] = []
        for (index, target) in targets.enumerated() {
            guard case .newColumn(let type) = target else { continue }
            columns.append(.init(key: String(index), name: names[index], kind: kind, type: type))
        }
        return columns
    }

    /// - Parameter rows: Without the headings.
    public func records(from rows: [[String]]) -> [ImportedRecord] { rows.map(record) }

    private func record(_ cells: [String]) -> ImportedRecord {
        var record = ImportedRecord(kind: kind, name: "")
        var first: [String] = [], last: [String] = [], addresses: [String] = [], notes: [(heading: String, text: String, isNotes: Bool)] = []
        var role: (heading: String, text: String)?, roleLinks: Range<Int>?
        for (index, target) in targets.enumerated() {
            let text = index < cells.count ? DelimitedText.unguarded(cells[index].trimmingCharacters(in: .whitespacesAndNewlines)) : ""
            guard !text.isEmpty else { continue }
            switch target {
            case .ignore: break
            case .field(let field) where OtherContactInfo.fields.contains(field):
                var several = Self.several(in: text)[...]
                if field == .address { addresses += several.popFirst().map { [$0] } ?? [] }
                else if record.values[.field(field)] == nil { record.values[.field(field)] = several.popFirst() }
                record.extraContacts += several.map { .init(field: field, value: $0) }
            case .field(let field) where record.values[.field(field)] == nil: record.values[.field(field)] = text
            case .custom(let id) where record.values[.custom(id)] == nil: record.values[.custom(id)] = text
            case .field, .custom, .notes: notes.append((names[index], text, target == .notes))
            case .firstName: first.append(text)
            case .lastName: last.append(text)
            case .newColumn: record.newValues[String(index)] = text
            case .tags: record.tags += Self.tagNames(in: text)
            case .linked(let kind, let label):
                let start = record.links.count
                for name in Self.linkedNames(in: text) { record.links.append(.init(name: name, kind: kind, label: label)) }
                if roleLinks == nil, record.links.count > start { roleLinks = start..<record.links.count }
            case .role where role == nil: role = (names[index], text)
            case .role: notes.append((names[index], text, false))
            }
        }
        if let role {
            // With nobody to have it with, it goes in the notes so it isn't lost.
            if let roleLinks { for index in roleLinks { record.links[index].role = role.text } } else { notes.append((role.heading, role.text, false)) }
        }
        if !addresses.isEmpty { record.values[.field(.address)] = addresses.joined(separator: ", ") }
        // One notes column goes in as it is. Anything else says which column it came from.
        record.notes = notes.count == 1 && notes[0].isNotes ? [notes[0].text] : notes.map { "\($0.heading): \($0.text)" }

        let full = (first + last).joined(separator: " ")
        record.name = record.values.removeValue(forKey: .field(.name)) ?? (full.isEmpty ? record.values[.field(.email)] ?? "" : full)
        if kind == .person, record.values[.field(.sortName)] == nil, !first.isEmpty, !last.isEmpty {
            record.values[.field(.sortName)] = last.joined(separator: " ") + ", " + first.joined(separator: " ")
        }
        return record
    }

    /// Google puts several emails, phones, websites or addresses in one cell, with `:::` between them.
    static func several(in text: String) -> [String] { text.split(separator: ":::").compactMap { RecordRepository.cleaned(String($0)) } }

    /// Commas or semicolons between them, or Google's `:::`. Google's own groups, like `* starred`, are left out.
    static func tagNames(in text: String) -> [String] {
        let commas = text.replacing(":::", with: ",").map { $0 == ";" || $0.isNewline ? "," : $0 }
        return Tag.names(in: String(commas)).filter { !$0.hasPrefix("* ") }
    }

    /// Semicolons or line breaks between them, because a name can have a comma.
    static func linkedNames(in text: String) -> [String] {
        var names: [String] = []
        for part in text.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
            guard let name = RecordRepository.cleaned(String(part)), !names.contains(where: { $0.readsAs == name.readsAs }) else { continue }
            names.append(name)
        }
        return names
    }
}
