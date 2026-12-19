import SwiftUI

@main
struct RosterApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        // macOS would otherwise save pictures of the windows to disk to restore them later.
        Window("Roster", id: "main") {
            MainView()
                .background(ScreenShareProtected(protection: model.protection))
                .environment(model)
        }
        .restorationBehavior(.disabled)
        .commands { RosterCommands(model: model) }

        Settings {
            SettingsView()
                .background(ScreenShareProtected(protection: model.protection))
                .environment(model)
        }
        .restorationBehavior(.disabled)
    }
}
