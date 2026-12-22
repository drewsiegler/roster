import RosterKit
import SwiftUI

/// The selected record, or a line saying why there isn't one.
struct DetailView: View {
    let records: RecordsModel

    var body: some View {
        if let record = records.detail {
            // A new view for each record, so nothing typed in one can end up in another.
            RecordDetailView(records: records, record: record).id(record.id)
        } else if records.selection.count > 1 {
            ContentUnavailableView("\(records.selection.count) records selected", systemImage: "checklist")
        } else {
            ContentUnavailableView("No record selected", systemImage: "sidebar.right")
        }
    }
}

/// What has the cursor in the detail column.
enum DetailFocus: Hashable { case field(ColumnID), notes }

private struct RecordDetailView: View {
    let records: RecordsModel
    let record: Record
    @FocusState private var focus: DetailFocus?

    var body: some View {
        Form {
            Section { header }
            // Who came is the point of an event.
            if record.kind == .event { LinksSection(records: records) }
            Section {
                // Not `.focused`, or the date would count as a text field and lose the cursor after each part of it.
                FollowUpRow(records: records, record: record, leaveTextField: leaveTextField)
                if record.row.followUpOn != nil {
                    NamedTextField("About", text: text(.followUpNote), axis: .vertical)
                        .focused($focus, equals: .field(.field(.followUpNote)))
                        .onSubmit { records.saveDrafts() }
                }
                ForEach(RecordField.fields(for: record.kind).filter(isShown), id: \.self) { row($0) }
            }
            let fields = records.fields(of: record.kind)
            if !fields.isEmpty {
                Section {
                    ForEach(fields) { CustomFieldRow(records: records, record: record, field: $0, focus: $focus, leaveTextField: leaveTextField) }
                }
            }
            if record.kind != .event { LinksSection(records: records) }
            WikiSection(records: records)
            if record.kind.hasStances { StancesSection(records: records) }
            if record.kind == .issue { SpectrumSection(records: records) }
            ActivitySection(records: records, recordID: record.id)
            Section("Notes") {
                TextEditor(text: Binding { records.notes(of: record) } set: { records.draftNotes($0, of: record.id) })
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 160)
                    .focused($focus, equals: .notes)
                    .accessibilityLabel("Notes")
            }
            Section {
                LabeledContent("Added", value: record.row.display(.createdAt, levels: [:]))
                LabeledContent("Changed", value: record.row.display(.updatedAt, levels: [:]))
                if record.archivedAt != nil {
                    LabeledContent("Archived", value: record.row.display(.archivedAt, levels: [:]))
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        // These can send what's typed to other parts of macOS, or keep it in files outside Roster.
        .autocorrectionDisabled()
        .writingToolsBehavior(.disabled)
        .onChange(of: focus) { records.saveDrafts() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: record.kind.symbol)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(record.kind.singular)
                NamedTextField("Name", text: text(.name), axis: .vertical, showsTitle: false)
                    .labelsHidden()
                    .font(.title2.bold())
                    .textFieldStyle(.plain)
                    .focused($focus, equals: .field(.field(.name)))
                    .onSubmit { records.saveDrafts() }
            }
            let level = records.levels[record.kind]?.first { $0.rank == record.engagementRank }
            if level != nil || record.row.followUpOn != nil {
                FlowLayout {
                    if let level { EngagementChip(level: level) }
                    if let day = record.row.followUpOn { FollowUpChip(day: day, today: records.today) }
                }
            }
            if let contact { Text(contact).font(.callout).foregroundStyle(.secondary) }
        }
    }

    private var contact: String? {
        if let date = record.row.lastContactAt.flatMap(Timestamp.date) { return "Last contact: \(ShortDay.text(date))" }
        return [.person, .org].contains(record.kind) ? "Never contacted" : nil
    }

    @ViewBuilder private func row(_ field: RecordField) -> some View {
        switch field {
        case .engagement:
            EngagementPicker(levels: records.levels[record.kind] ?? [], rank: record.engagementRank) {
                leaveTextField()
                records.setEngagement($0, for: [record.id])
            }
        case .status:
            Picker(field.title, selection: value(.status)) {
                Text("None").tag(String?.none)
                Divider()
                ForEach(RecordField.statuses, id: \.self) { Text($0.capitalized).tag(String?.some($0)) }
            }
        case .startsAt, .endsAt:
            DateRow(field: field, isDay: record.row.hasDaysOnly, value: value(field))
        case .tags:
            LabeledContent(field.title) {
                TagField(text: text(.tags), suggestions: records.tags.map(\.tag.name), isPlain: true) {
                    records.saveDrafts()
                } onCancel: {
                    records.discardDraft(of: .tags, in: record.id)
                }
            }
        case .category:
            HStack {
                textField(field)
                Menu {
                    ForEach(record.kind.suggestedCategories, id: \.self) { category in
                        Button(category) {
                            records.type(category, in: .category, of: record.id)
                            records.saveDrafts()
                        }
                    }
                } label: {
                    Label("Suggested categories", systemImage: "chevron.up.chevron.down").labelStyle(.iconOnly)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        case .email:
            HStack {
                textField(field)
                if records.canWriteEmail { button("Write Email", "envelope", records.writeEmail) }
            }
        case .address:
            HStack {
                textField(field)
                if records.canOpenMap { button("Open in Maps", "map", records.openMap) }
            }
        default:
            textField(field)
        }
    }

    private func button(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(.borderless).help(title)
    }

    private func textField(_ field: RecordField) -> some View {
        NamedTextField(field.title, text: text(field))
            .focused($focus, equals: .field(.field(field)))
            .onSubmit { records.saveDrafts() }
    }

    private func isShown(_ field: RecordField) -> Bool {
        switch field {
        // The header and the follow-up row have these.
        case .name, .createdAt, .updatedAt, .lastContact, .followUpOn, .followUpNote: false
        default: true
        }
    }

    private func text(_ field: RecordField) -> Binding<String> {
        Binding { records.text(of: field, in: record) } set: { records.type($0, in: field, of: record.id) }
    }

    /// For menus and dates, which save as soon as they change.
    private func value(_ field: RecordField) -> Binding<String?> {
        Binding { record.row[field] } set: {
            leaveTextField()
            records.edit(field, to: $0, for: [record.id])
        }
    }

    /// A text field has its own undo history, so while the cursor is in one, ⌘Z can't undo a menu or a date.
    private func leaveTextField() {
        if case .field = focus { focus = nil }
    }
}
