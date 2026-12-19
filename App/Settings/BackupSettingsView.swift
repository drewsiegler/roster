import AppKit
import RosterKit
import SwiftUI

struct BackupSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var newest: Backup?
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Last backup", value: lastBackup)
                if model.settings.lastBackupFailed {
                    Label("The last try didn’t work. Check that your Mac has free space, then try again.", systemImage: "exclamationmark.triangle")
                }
                Picker("Keep backups for the last", selection: Binding(get: { model.settings.backupsToKeep }, set: model.setBackupsToKeep)) {
                    ForEach(AppSettings.backupChoices, id: \.self) { Text("\($0) days").tag($0) }
                }
                HStack {
                    Button("Back Up Now", action: backUp)
                    Button("Show in Finder", action: showInFinder).disabled(newest == nil)
                }
            } footer: {
                Text("Roster backs up when it locks, if anything changed. Days you don’t use it don’t count.")
            }
            Section {
                HStack {
                    Button("Export Encrypted Backup…") { Task { await export() } }
                    Button("Restore from Backup…") {
                        // The questions are in the main window, which may be closed.
                        openWindow(id: "main")
                        Task { await model.restore.start() }
                    }
                }
                if let message { Text(message).foregroundStyle(.secondary) }
            } footer: {
                Text("Backups have the same key as Roster. To open one on another Mac, you need your recovery key.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: refresh)
    }

    private var lastBackup: String {
        newest?.madeText ?? "None yet. Roster makes one when it locks."
    }

    private func refresh() { newest = model.vault.backups.list().first { !$0.isBeforeRestore } }

    private func backUp() {
        message = nil
        try? model.backUpNow()
        refresh()
    }

    private func export() async {
        switch await model.exportByAsking() {
        case true: message = "Exported. Keep it somewhere safe."
        case false: message = AppModel.exportFailed
        case nil: message = nil
        }
    }

    private func showInFinder() {
        if let newest { NSWorkspace.shared.activateFileViewerSelecting([newest.url]) }
    }
}

extension AppModel {
    static let exportFailed = "Roster couldn’t export the backup. Check that the disk is connected and has free space, then try again."

    /// Asks where to export to. Returns whether it worked, or nil if Drew canceled.
    func exportByAsking() async -> Bool? {
        guard let url = await panels.chooseDestination("Roster \(Timestamp.day(from: .now)).rosterbackup") else { return nil }
        do {
            try await exportBackup(to: url)
            return true
        } catch {
            return false
        }
    }
}

extension Backup {
    /// When it was made, like "Today at 8:40 AM".
    var madeText: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}
