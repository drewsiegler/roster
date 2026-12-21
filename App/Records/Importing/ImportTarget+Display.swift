import RosterKit

extension ImportTarget {
    /// What a column can become for records of one kind, as the column's menu names it.
    static func choices(for kind: RecordKind, fields: [CustomField], types: [LinkType]) -> [(value: ImportTarget, name: String)] {
        var choices: [(value: ImportTarget, name: String)] = [(.ignore, "Don’t Import"), (.field(.name), RecordField.name.title)]
        if kind == .person { choices += [(.firstName, "First Name"), (.lastName, "Last Name")] }
        for field in RecordField.fields(for: kind) where ![.name, .tags].contains(field) && field.style(for: kind) != .readOnly {
            choices.append((.field(field), field.title))
        }
        choices += [(.notes, "Notes"), (.tags, "Tags")]
        let linked = RecordKind.allCases.flatMap { other in
            LinkType.labels(in: types, from: [kind], to: other).map { (value: ImportTarget.linked(other, $0), name: "Linked \(other.singular): \($0.text)") }
        }
        choices += linked
        if !linked.isEmpty { choices.append((.role, "Role in the Linked Records")) }
        choices += fields.filter { $0.kind == kind }.map { (.custom($0.id), "\($0.name) (your column)") }
        choices += FieldType.allCases.map { (.newColumn($0), "New Column: \($0.title)") }
        return choices
    }
}

extension DuplicateGroup.Reason {
    /// Why two records may be the same.
    var title: String {
        switch self {
        case .email: "Same email"
        case .phone: "Same phone"
        case .name: "Same name"
        case .similarName: "Similar name"
        }
    }
}
