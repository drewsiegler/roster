import RosterKit
import SwiftUI

struct LadderSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let records = model.records { LadderEditor(ladders: records.ladders).id(records.id) }
    }
}

private struct LadderEditor: View {
    @Environment(AppModel.self) private var model
    @Bindable var ladders: LaddersModel
    /// A level's ID.
    @FocusState private var cursor: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 28) {
                ForEach(LaddersModel.Ladder.all) { ladder in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ladder.title).font(.headline)
                        ForEach(ladders.levels(of: ladder)) { use in row(use) }
                        if !ladders.uses.isEmpty, ladders.levels(of: ladder).isEmpty { Text("No levels").foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    // Tab goes down one ladder before it goes to the next.
                    .focusSection()
                }
            }
            .frame(minHeight: 170, alignment: .top)
            HStack {
                Button("Add…", action: ladders.askToAdd).keyboardShortcut("n")
                Button("Remove…") { if let current = ladders.current { ladders.askToRemove(current) } }
                    .keyboardShortcut("r")
                    .disabled(ladders.current == nil)
            }
            VStack(alignment: .leading, spacing: 4) {
                if let problem = ladders.problem {
                    Text(problem).foregroundStyle(.red)
                } else {
                    Text("The strongest level is at the top, and each number is how many records are on it.")
                }
                Text("⌘N adds a level above the one you’re on, and ⌘R removes it. Doing either clears what you can undo.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .task { await ladders.follow() }
        .task(id: ladders.uses.isEmpty) { await placeCursor() }
        .onChange(of: cursor) { _, id in
            ladders.saveNames()
            if let id { ladders.currentID = id }
        }
        .onChange(of: ladders.cursorRequests) { cursor = ladders.currentID }
        .sheet(item: $ladders.sheet) { sheet in
            Group {
                switch sheet {
                case .add(let ladder, let rank): AddLevelSheet(ladders: ladders, ladder: ladder, above: rank)
                case .remove(let use): RemoveLevelSheet(ladders: ladders, use: use)
                }
            }
            .background(ScreenShareProtected(protection: model.protection))
        }
    }

    /// Puts the cursor in the first level. A window that's just opening can drop the first request.
    private func placeCursor() async {
        guard let first = ladders.levels(of: LaddersModel.Ladder.all[0]).first?.id else { return }
        for _ in 1...20 where cursor == nil && !Task.isCancelled {
            cursor = first
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func row(_ use: LevelUse) -> some View {
        HStack(spacing: 6) {
            NamedTextField(
                use.level.name, text: Binding { ladders.text(use.level) } set: { ladders.type($0, for: use.level) },
                prompt: Text(use.level.name))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .writingToolsBehavior(.disabled)
                .focused($cursor, equals: use.id)
                .onSubmit(ladders.saveNames)
                .onExitCommand(perform: ladders.discardNames)
            Text(use.count.formatted())
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 22, alignment: .trailing)
                .accessibilityLabel(use.countText)
        }
    }
}

extension LevelUse {
    /// Like "2 people are on this level."
    var countText: String {
        count == 1 ? "1 \(level.kind.singular.lowercased()) is on this level."
            : "\(count.formatted()) \(level.kind.plural.lowercased()) are on this level."
    }
}
