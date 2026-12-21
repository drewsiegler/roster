/// What a row of a spreadsheet and a contact card both turn into, before anything is checked.
public struct ImportedRecord: Equatable, Sendable {
    public struct Link: Equatable, Sendable {
        public var name: String
        public var kind: RecordKind
        public var label: LinkLabel
        public var role: String?

        public init(name: String, kind: RecordKind, label: LinkLabel, role: String? = nil) {
            self.name = name
            self.kind = kind
            self.label = label
            self.role = role
        }
    }

    /// A second email, phone or website, which goes under "Other contact info" in the notes.
    public struct Contact: Equatable, Sendable {
        public var field: RecordField
        public var value: String

        public init(field: RecordField, value: String) {
            self.field = field
            self.value = value
        }
    }

    public var kind: RecordKind
    /// Blank if the row has neither a name nor an email, so it's skipped.
    public var name: String
    /// As they were written, for Roster's fields and Drew's columns. The name isn't here.
    public var values: [ColumnID: String]
    /// For new columns, by `ImportPreview.NewColumn.key`.
    public var newValues: [String: String]
    public var tags: [String]
    public var links: [Link]
    public var extraContacts: [Contact]
    /// Paragraphs of the notes.
    public var notes: [String]

    public init(
        kind: RecordKind, name: String, values: [ColumnID: String] = [:], newValues: [String: String] = [:], tags: [String] = [],
        links: [Link] = [], extraContacts: [Contact] = [], notes: [String] = []
    ) {
        self.kind = kind
        self.name = name
        self.values = values
        self.newValues = newValues
        self.tags = tags
        self.links = links
        self.extraContacts = extraContacts
        self.notes = notes
    }
}
