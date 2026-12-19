import RosterKit
import SwiftUI

/// The menu bar. Screen-share protection can't hide it, so nothing here may show a name from Drew's records.
struct RosterCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Lock Roster") { model.lock(.menu) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!model.isUnlocked)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Record") { model.records?.newRecord() }
                .keyboardShortcut("n")
                .disabled(model.records == nil)
            Menu("New") {
                ForEach(RecordKind.allCases, id: \.self) { kind in
                    Button(kind.singular) { model.records?.newRecord(kind) }
                }
            }
            .disabled(model.records == nil)
            Button("New Record of Any Kind…") { model.records?.isPickingKind = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.records == nil)
        }
        SidebarCommands()
        CommandGroup(before: .sidebar) {
            ForEach(Array(RecordKind.allCases.enumerated()), id: \.element) { index, kind in
                Button(kind.plural) { model.records?.section = .kind(kind) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            .disabled(model.records == nil)
            Button("Archive") { model.records?.section = .archive }
                .disabled(model.records == nil)
            Divider()
            // These are only Roster's own columns. The ones Drew adds (M5) can't be here, because their names can be private.
            Menu("Columns") {
                ForEach(model.records?.layout.columns.compactMap(\.field) ?? [], id: \.self) { field in
                    Toggle(field.title, isOn: isShown(field)).disabled(field == .name)
                }
            }
            .disabled(model.records == nil)
            Divider()
        }
        #if DEBUG
        CommandMenu("Debug") {
            Button("Generate 10,000 Sample Records") {
                Task { await model.records?.generateSampleRecords(count: 10_000) }
            }
            .disabled(model.records == nil)
            Button("Rebuild Search Index") { model.records?.rebuildSearchIndex() }
                .disabled(model.records == nil)
            Divider()
            Button("Delete Keychain Item and Lock") { model.deleteKeychainItemAndLock() }
                .disabled(!model.isUnlocked)
            Button("Start Over") { model.startOver() }
        }
        #endif
    }

    private func isShown(_ field: RecordField) -> Binding<Bool> {
        Binding {
            model.records?.layout.columns.contains { $0.field == field && $0.isVisible } ?? false
        } set: {
            model.records?.setColumn(field, isVisible: $0)
        }
    }
}
