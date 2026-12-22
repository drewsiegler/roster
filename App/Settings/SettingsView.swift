import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isUnlocked {
            TabView {
                Tab("Security", systemImage: "lock") { SecuritySettingsView() }
                Tab("Lists", systemImage: "list.bullet") { ListSettingsView() }
                Tab("Columns", systemImage: "tablecells") { ColumnSettingsView() }
                Tab("Ladders", systemImage: "stairs") { LadderSettingsView() }
                Tab("Link Types", systemImage: "link") { LinkTypeSettingsView() }
                Tab("Obsidian", systemImage: "doc.text") { ObsidianSettingsView() }
                Tab("Backups", systemImage: "externaldrive") { BackupSettingsView() }
            }
            .frame(width: 580)
        } else {
            ContentUnavailableView(
                "Roster is locked", systemImage: "lock", description: Text("Unlock it in the main window to change settings.")
            )
            .frame(width: 580, height: 260)
        }
    }
}
