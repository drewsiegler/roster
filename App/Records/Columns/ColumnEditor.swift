import RosterKit
import SwiftUI

/// Makes a column, or changes one.
struct ColumnEditor: View {
    let records: RecordsModel
    @Bindable var draft: ColumnDraft
    /// Gets the column's ID once it's saved.
    var onSave: (String) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @FocusState private var cursor: Cursor?

    private enum Cursor: Hashable { case name, choice(String) }

    private var isInChoice: Bool { if case .choice = cursor { true } else { false } }

    var body: some View {
        Group {
            if let losing = draft.losing { question(losing) } else { editor }
        }
        .padding(20)
        .frame(width: 400)
        .autocorrectionDisabled()
        .writingToolsBehavior(.disabled)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.isNew ? "New Column" : "Edit Column").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                GridRow {
                    Text("Name")
                    NamedTextField("Name", text: $draft.name, prompt: Text("Like Neighborhood"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .focused($cursor, equals: .name)
                }
                GridRow {
                    Text("Type")
                    if draft.types.count > 1 {
                        KeyboardPicker(title: "Type", selection: $draft.type, choices: draft.types.map { ($0, $0.title) })
                    } else {
                        Text(draft.type.title).foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    Text("For")
                    if draft.isNew {
                        KeyboardPicker(title: "For", selection: $draft.kind, choices: RecordKind.allCases.map { ($0, $0.plural) })
                    } else {
                        Text(draft.kind.plural).foregroundStyle(.secondary)
                    }
                }
            }
            if draft.type.hasChoices { choices }
            if let complaint = draft.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                // While the cursor is in a choice, Return goes on to the next one.
                Button(draft.isNew ? "Add Column" : "Save") { save() }.keyboardShortcut(isInChoice ? nil : .defaultAction)
            }
        }
        .onAppear { if cursor == nil { cursor = .name } }
        .onChange(of: cursor) { if case .choice(let id) = cursor { draft.currentChoice = id } }
        .onChange(of: draft.type) { if draft.isNew, draft.type.hasChoices { draft.currentChoice = draft.choices.first?.id } }
        .task(id: draft.cursorRequests) { await placeCursor() }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Choices")
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach($draft.choices) { $choice in
                            NamedTextField("Choice", text: $choice.name, prompt: Text("Like Downtown"))
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .focused($cursor, equals: .choice(choice.id))
                                .onSubmit(submitChoice)
                                .id(choice.id)
                        }
                    }
                    .padding(2)
                }
                .frame(height: min(CGFloat(draft.choices.count) * 29 + 4, 210))
                .onChange(of: draft.cursorRequests) { if let id = draft.currentChoice { scroller.scrollTo(id) } }
            }
            HStack {
                Button("Add Choice") { draft.addChoice() }.keyboardShortcut("n")
                Button("Remove") { draft.removeChoice() }.keyboardShortcut("r").disabled(draft.currentChoice == nil)
                Spacer()
                Button("Move Up", systemImage: "chevron.up") { draft.moveChoice(by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!draft.canMoveChoice(by: -1))
                Button("Move Down", systemImage: "chevron.down") { draft.moveChoice(by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(!draft.canMoveChoice(by: 1))
            }
            .labelStyle(.iconOnly)
            .controlSize(.small)
            Text("Return adds the next choice, and on an empty one it’s done. ⌘N adds, ⌘R removes, and ⌥⌘↑ and ⌥⌘↓ move the one you’re on. The table sorts in this order.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func question(_ losing: ColumnDraft.Loss) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remove \(losing.choices.map { "“\($0)”" }.formatted(.list(type: .and)))?").font(.headline)
            Text("\(draft.kind.count(losing.count)) \(losing.count == 1 ? "has" : "have") \(losing.choices.count == 1 ? "it" : "some of them"). Removing can’t be undone.")
            HStack {
                Spacer()
                Button("Remove", role: .destructive) { save(losingChoices: true) }
                Button("Cancel", role: .cancel) { draft.losing = nil }.keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onExitCommand { draft.losing = nil }
    }

    /// Return in a choice.
    private func submitChoice() {
        let current = draft.choices.first { $0.id == draft.currentChoice }?.name ?? ""
        if current.allSatisfy(\.isWhitespace) { save() } else { draft.addChoice() }
    }

    private func save(losingChoices: Bool = false) {
        let id = draft.id
        guard records.save(draft, losingChoices: losingChoices) else { return }
        dismiss()
        onSave(id)
    }

    /// A choice that was just added can take a moment to get its field.
    private func placeCursor() async {
        guard draft.cursorRequests > 0, let id = draft.currentChoice else { return }
        for _ in 1...20 where cursor != .choice(id) && !Task.isCancelled {
            cursor = .choice(id)
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

extension RecordKind {
    /// "1 person", or "1,200 people".
    func count(_ count: Int) -> String { "\(count.formatted()) \((count == 1 ? singular : plural).lowercased())" }
}
