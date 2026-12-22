import RosterKit
import SwiftUI

struct LinkTypeSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let records = model.records { LinkTypeList(types: records.linkTypes).id(records.id) }
    }
}

private struct LinkTypeList: View {
    @Environment(AppModel.self) private var model
    @Bindable var types: LinkTypesModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Table(types.types, selection: $types.selection) {
                TableColumn("Reads as") { use in
                    Text(use.type.readsText).foregroundStyle(use.type.isHidden ? .secondary : .primary)
                }
                .width(min: 140, ideal: 200)
                TableColumn("Links") { use in Text(use.type.kindsText).foregroundStyle(.secondary) }
                    .width(min: 100, ideal: 190)
                TableColumn("Used") { use in Text(use.count.formatted()).monospacedDigit().foregroundStyle(.secondary) }
                    .width(44)
                TableColumn("Show") { use in
                    Toggle("Show \(use.type.name)", isOn: Binding(get: { !use.type.isHidden }, set: { types.setHidden(!$0, use.id) }))
                        .labelsHidden()
                }
                .width(40)
            }
            .tableStyle(.bordered)
            .frame(height: 300)
            .focused($isFocused)
            .onDeleteCommand(perform: types.deleteSelected)
            .onKeyPress(.space) {
                guard let selected = types.selected else { return .ignored }
                types.setHidden(!selected.type.isHidden, selected.id)
                return .handled
            }
            HStack {
                Button("Add…") { types.sheet = .add }.keyboardShortcut("n")
                Button("Rename…", action: types.renameSelected)
                    .keyboardShortcut(.defaultAction)
                    .disabled(types.selected == nil)
                Button("Delete", action: types.deleteSelected).disabled(types.selected?.canDelete != true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(explanation)
                Text("⌘N adds one, Return renames, Space shows or hides, and Delete deletes.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .task { await types.follow() }
        .onAppear { isFocused = true }
        .sheet(item: $types.sheet) { sheet in
            LinkTypeSheet(types: types, sheet: sheet).background(ScreenShareProtected(protection: model.protection))
        }
    }

    private var explanation: String {
        if let problem = types.problem { return problem }
        guard let selected = types.selected, !selected.canDelete else {
            return "A hidden type isn’t offered for new links. Links that already use it stay."
        }
        return (selected.type.isBuiltIn ? LinkError.builtInType : .typeInUse).complaint
    }
}

/// Adds a link type, or renames one.
struct LinkTypeSheet: View {
    let types: LinkTypesModel
    let type: LinkType?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LinkTypeDraft
    @State private var complaint: String?
    @FocusState private var isFocused: Bool

    init(types: LinkTypesModel, sheet: LinkTypesModel.Sheet) {
        self.types = types
        if case .rename(let type) = sheet { self.type = type } else { type = nil }
        _draft = State(initialValue: type.map(LinkTypeDraft.init) ?? LinkTypeDraft())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(type == nil ? "Add Link Type" : "Rename Link Type").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                row("Reads as", $draft.name, "Like mentors").focused($isFocused)
                if !draft.isSymmetric { row("From the other side", $draft.inverseName, "Like mentored by") }
            }
            if type == nil {
                KeyboardToggle("It reads the same from both sides", isOn: $draft.isSymmetric)
                HStack(alignment: .top, spacing: 40) {
                    if draft.isSymmetric {
                        KindChecks(title: "Links any of these", kinds: $draft.fromKinds)
                    } else {
                        KindChecks(title: "From", kinds: $draft.fromKinds)
                        KindChecks(title: "To", kinds: $draft.toKinds)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(draft.examples, id: \.self) { Text($0) }
            }
            .foregroundStyle(.secondary)
            if let complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(type == nil ? "Add" : "Rename") {
                    complaint = types.save(draft, renaming: type)
                    if complaint == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { isFocused = true }
        .onChange(of: draft) { complaint = nil }
    }

    private func row(_ title: String, _ text: Binding<String>, _ prompt: String) -> some View {
        GridRow {
            Text(title)
            NamedTextField(title, text: text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
        }
    }
}

private struct KindChecks: View {
    let title: String
    @Binding var kinds: Set<RecordKind>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            ForEach(RecordKind.allCases, id: \.self) { kind in
                KeyboardToggle(kind.plural, isOn: Binding(
                    get: { kinds.contains(kind) }, set: { if $0 { kinds.insert(kind) } else { kinds.remove(kind) } }))
            }
        }
    }
}
