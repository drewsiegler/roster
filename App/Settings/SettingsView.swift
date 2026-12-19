import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isUnlocked {
            TabView {
                Tab("Security", systemImage: "lock") { SecuritySettingsView() }
                Tab("Backups", systemImage: "externaldrive") { BackupSettingsView() }
            }
            .frame(width: 500)
        } else {
            ContentUnavailableView(
                "Roster is locked", systemImage: "lock", description: Text("Unlock it in the main window to change settings.")
            )
            .frame(width: 500, height: 260)
        }
    }
}
