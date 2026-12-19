import SwiftUI

struct RosterCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Lock Roster") { model.vault.lock() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!model.isUnlocked)
        }
        #if DEBUG
        CommandMenu("Debug") {
            Button("Delete Keychain Item and Lock") { model.deleteKeychainItemAndLock() }
                .disabled(!model.isUnlocked)
        }
        #endif
    }
}
