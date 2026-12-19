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
                if let failure = model.settings.lastBackupFailure {
                    Label(failure.settingsText, systemImage: "exclamationmark.triangle")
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
                    .disabled(!model.canAskInMainWindow)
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
        case .done: message = "Exported. Keep it somewhere safe."
        case .failed(let problem): message = problem
        case nil: message = nil
        }
    }

    private func showInFinder() {
        if let newest { NSWorkspace.shared.activateFileViewerSelecting([newest.url]) }
    }
}

extension AppModel {
    enum ExportResult: Equatable {
        case done
        case failed(String)
    }

    /// Asks where to export to. Returns nil if Drew canceled.
    func exportByAsking() async -> ExportResult? {
        guard let url = await panels.chooseDestination("Roster \(Timestamp.day(from: .now)).rosterbackup") else { return nil }
        do {
            try await exportBackup(to: url)
            return .done
        } catch where VaultSession.isDamage(error) {
            return .failed("Roster’s data file is damaged, so it can’t be exported. Restore a backup instead.")
        } catch {
            return .failed("Roster couldn’t export the backup. Check that the disk is connected and has free space, then try again.")
        }
    }
}

extension BackupFailure {
    /// For the main window.
    var warning: String {
        switch self {
        case .damaged: "Roster’s data file is damaged, so new backups don’t work. Restore a backup in Roster → Settings → Backups."
        case .other: "Roster’s last backup didn’t work. Check that your Mac has free space, then choose Back Up Now in Roster → Settings → Backups."
        }
    }

    var settingsText: String {
        switch self {
        case .damaged: "Roster’s data file is damaged, so new backups don’t work. Restore one of your backups."
        case .other: "The last try didn’t work. Check that your Mac has free space, then try again."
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
