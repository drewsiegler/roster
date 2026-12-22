import AppKit
import RosterKit
import SwiftUI

/// The menu bar. Screen-share protection can't hide it, so nothing here may show a name from Drew's records.
struct RosterCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Lock Roster") { model.lock(.menu) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!model.isUnlocked)
        }
        // Services send selected text to other apps.
        CommandGroup(replacing: .systemServices) {}
        CommandGroup(replacing: .newItem) {
            Button("New Record") { model.records?.newRecord() }
                .keyboardShortcut("n")
                .disabled(!canAct)
            Menu("New") {
                ForEach(RecordKind.allCases, id: \.self) { kind in
                    Button(kind.singular) { model.records?.newRecord(kind) }
                }
            }
            .disabled(!canAct)
            Button("New Record of Any Kind…") { model.records?.sheet = .newRecord }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!canAct)
        }
        CommandGroup(replacing: .importExport) {
            Button("Import CSV…") {
                openWindow(id: "main")
                Task { await model.importByAsking() }
            }
            .disabled(!canAct)
            Button("Import vCards…") {
                openWindow(id: "main")
                Task { await model.importCardsByAsking() }
            }
            .disabled(!canAct)
            Button("Log an Email…") {
                openWindow(id: "main")
                Task { await model.logEmailByAsking() }
            }
            .disabled(!canAct)
            Divider()
            Button("Export List as CSV…") {
                openWindow(id: "main")
                model.records?.askToExportList()
            }
            .disabled(!canAct || model.records?.canExportList != true)
            Button("Export vCards…") {
                openWindow(id: "main")
                model.records?.askToExportCards()
            }
            .disabled(!canAct || model.records?.canExportCards != true)
            Button("Export Everything as JSON…") {
                openWindow(id: "main")
                model.records?.askToExportEverything()
            }
            .disabled(!canAct)
            Divider()
            Button("Back Up Now") {
                openWindow(id: "main")
                model.backUpFromMenu()
            }
            .disabled(!canAct)
            Button("Export Encrypted Backup…") {
                Task { if case .failed(let problem) = await model.exportByAsking() { model.records?.problem = problem } }
            }
            .disabled(!canAct)
            Button("Restore from Backup…") {
                openWindow(id: "main")
                Task { await model.restore.start() }
            }
            .disabled(!canAct)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find Records") { model.records?.searchRequests += 1 }
                .keyboardShortcut("f")
                .disabled(!canAct)
            Button("Clear Filters") { model.records?.clearFilters() }
                .disabled(!canAct || model.records?.hasFilters != true)
        }
        SidebarCommands()
        CommandGroup(before: .sidebar) {
            ForEach(Array(RecordKind.allCases.enumerated()), id: \.element) { index, kind in
                Button(kind.plural) { model.records?.section = .kind(kind) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            .disabled(!canAct)
            ForEach(RecordsModel.Section.smart + [.archive], id: \.self) { section in
                Button(section.title) { model.records?.section = section }
            }
            .disabled(!canAct)
            Button("Spectrum") { model.records?.openSpectrum() }
                .disabled(!canAct || model.records?.canOpenSpectrum != true)
            Divider()
            Button("Jump to Record…") {
                // Settings may be in front.
                openWindow(id: "main")
                model.records?.askToJump()
            }
                .keyboardShortcut("k")
                .disabled(!canAct)
            Button("Back") { model.records?.goBack() }
                .keyboardShortcut("[")
                .disabled(!canAct || model.records?.history.back.isEmpty != false)
            Button("Forward") { model.records?.goForward() }
                .keyboardShortcut("]")
                .disabled(!canAct || model.records?.history.forward.isEmpty != false)
            Divider()
            Button("Sort…") {
                // Settings may be in front.
                openWindow(id: "main")
                model.records?.askToSort()
            }
            .disabled(!canAct || model.records?.canSort != true)
            Button("Filter…") {
                // Settings may be in front.
                openWindow(id: "main")
                model.records?.askToFilter()
            }
            .disabled(!canAct || model.records?.canFilter != true)
            Toggle("Overdue Follow-up", isOn: filter(\.isOnlyOverdue)).disabled(!canAct || model.records?.canShowOnlyOverdue != true)
            Toggle("Include Archived", isOn: filter(\.includesArchived)).disabled(!canAct || model.records?.canIncludeArchived != true)
            Divider()
            // These are only Roster's own columns. The ones Drew adds can't be here, because their names can be private.
            Menu("Columns") {
                ForEach(model.records?.layout.columns.compactMap(\.id.field) ?? [], id: \.self) { field in
                    Toggle(field.title, isOn: isShown(field)).disabled(field == .name)
                }
            }
            .disabled(model.records == nil)
            Divider()
        }
        CommandMenu("Records") {
            Button("Log Interaction…") {
                // Settings may be in front.
                openWindow(id: "main")
                model.records?.askToLog()
            }
                .keyboardShortcut("l")
                .disabled(!canAct)
            Button("Set Follow-up…") { model.records?.askForFollowUp() }
                .disabled(!canAct || model.records?.canSetFollowUp != true)
            Button("Follow-up Done") { model.records?.finishFollowUps() }
                .disabled(!canAct || model.records?.canFinishFollowUp != true)
            Divider()
            Button("Write Email…") { model.records?.writeEmail() }
                .disabled(!canAct || model.records?.canWriteEmail != true)
            Button("Open in Maps") { model.records?.openMap() }
                .disabled(!canAct || model.records?.canOpenMap != true)
            Divider()
            Button("Add Tags…") { model.records?.askForTags() }
                .disabled(!canAct || model.records?.targets.isEmpty != false)
            Button("Link to…") { model.records?.askToLink() }
                .disabled(!canAct || model.records?.targets.isEmpty != false)
            Button("Edit Links…") { model.records?.askToEditLinks() }
                .disabled(!canAct || model.records?.canEditLinks != true)
            Button("Link Note…") { model.records?.askToLinkNote() }
                .disabled(!canAct || model.records?.canLinkNote != true)
            Button("Edit Linked Notes…") { model.records?.askToEditNotes() }
                .disabled(!canAct || model.records?.canEditNotes != true)
            Button("Edit Activity…") { model.records?.askToEditActivity() }
                .disabled(!canAct || model.records?.canEditActivity != true)
            // The levels are in a sheet and not in a submenu, because Drew can rename them (M5).
            Button("Set Engagement…") { model.records?.askForEngagement() }
                .disabled(!canAct || model.records?.ladder == nil)
            Button("Set Stance…") { model.records?.askForStance() }
                .disabled(!canAct || model.records?.canSetStance != true)
            Button("Edit Stances…") { model.records?.askToEditStances() }
                .disabled(!canAct || model.records?.canEditStances != true)
            Button("Set Status…") { model.records?.askForStatus() }
                .disabled(!canAct || model.records?.canSetStatus != true)
            Button("Set Dates…") { model.records?.askForDates() }
                .disabled(!canAct || model.records?.canSetDates != true)
            Divider()
            Button("Merge…") { model.records?.askToMerge() }
                .disabled(!canAct || model.records?.canMerge != true)
            Button("Find Duplicates…") { model.records?.askToFindDuplicates() }
                .disabled(!canAct)
            Button("Archive") {
                if let records = model.records { Self.archive(records, event: NSApp.currentEvent, responder: NSApp.keyWindow?.firstResponder) }
            }
            .keyboardShortcut(.delete)
            .disabled(!canAct || model.records?.canArchive != true)
            Button("Restore") { model.records?.restoreTargets() }
                .disabled(!canAct || model.records?.canRestore != true)
            Button("Delete Forever…") { model.records?.askToDeleteForever() }
                .disabled(!canAct || model.records?.canDeleteForever != true)
            Divider()
            Button("New Column…") {
                // Settings may be in front.
                openWindow(id: "main")
                model.records?.askForNewColumn()
            }
            .disabled(!canAct)
            Button("Edit Columns…") {
                openWindow(id: "main")
                model.records?.askToEditColumns()
            }
            .disabled(!canAct)
            Divider()
            Button("Rename Tag…") { if let tag { model.records?.sheet = .renameTag(tag) } }
                .disabled(!canAct || tag == nil)
            Button("Delete Tag…") { if let tag { model.records?.sheet = .deleteTag(tag) } }
                .disabled(!canAct || tag == nil)
        }
        #if DEBUG
        CommandMenu("Debug") {
            Button("Generate 10,000 Sample Records") {
                Task { await model.records?.generateSampleRecords(count: 10_000) }
            }
            .disabled(model.records == nil)
            Button("Add Sample Columns") { Task { await model.records?.addSampleColumns() } }
                .disabled(model.records == nil)
            Button("Add Sample Stances") { Task { await model.records?.addSampleStances() } }
                .disabled(model.records == nil)
            Button("Rebuild Search Index") { model.records?.rebuildSearchIndex() }
                .disabled(model.records == nil)
            Divider()
            Button("Delete Keychain Item and Lock") { model.deleteKeychainItemAndLock() }
                .disabled(!model.isUnlocked)
            Button("Damage Database and Lock") { model.damageDatabaseAndLock() }
                .disabled(!model.isUnlocked)
            Button("Start Over") { model.startOver() }
        }
        #endif
    }

    /// False while a sheet is asking something.
    private var canAct: Bool { model.canActFromMenus }

    /// The tag whose list is showing.
    private var tag: Tag? {
        guard let records = model.records, case .tag(let id) = records.section else { return nil }
        return records.tags.first { $0.id == id }?.tag
    }

    /// The menu gets ⌘⌫ before the text does, so while Drew is typing this does what ⌘⌫ does in text. In Settings it
    /// does nothing, because the record it would archive is in the window behind.
    static func archive(_ records: RecordsModel, event: NSEvent?, responder: NSResponder?) {
        let isShortcut = event?.type == .keyDown && event?.keyCode == 51
        if isShortcut, let text = responder as? NSTextView {
            text.deleteToBeginningOfLine(nil)
        } else if isShortcut, isSettings(responder as? NSWindow ?? (responder as? NSView)?.window) {
            NSSound.beep()
        } else {
            records.archiveTargets()
        }
    }

    static func isSettings(_ window: NSWindow?) -> Bool {
        guard let window = window?.sheetParent ?? window else { return false }
        return window.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true
    }

    private func filter(_ isOn: ReferenceWritableKeyPath<RecordsModel, Bool>) -> Binding<Bool> {
        Binding { model.records?[keyPath: isOn] ?? false } set: { model.records?[keyPath: isOn] = $0 }
    }

    private func isShown(_ field: RecordField) -> Binding<Bool> {
        Binding {
            model.records?.layout.columns.contains { $0.id == .field(field) && $0.isVisible } ?? false
        } set: {
            model.records?.setColumn(field, isVisible: $0)
        }
    }
}
