import RosterKit
import SwiftUI

/// Where Drew's Obsidian vault is.
struct ObsidianSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?
    /// A folder that isn't a vault, until Drew says to use it anyway.
    @State private var doubtful: URL?

    var body: some View {
        Form {
            Section {
                LabeledContent("Vault", value: model.wiki.name ?? (model.wiki.isChosen ? "Can’t be read" : "None chosen"))
                HStack {
                    Button(model.wiki.isChosen ? "Choose Another…" : "Choose Vault…") { Task { await choose() } }
                    if model.wiki.isChosen { Button("Stop Using This Vault") { stop() } }
                }
                if let message { Text(message).foregroundStyle(.secondary) }
                if let doubtful {
                    Text(WikiVault.notAVault)
                    Button("Use It Anyway") { use(doubtful) }
                }
            } footer: {
                Text("To link a record to a note, choose Records → Link Note. Roster only reads the names of your notes. It never opens or changes one, and nothing in your vault shows what’s linked to it.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choose() async {
        (message, doubtful) = (nil, nil)
        guard let folder = await model.panels.chooseWiki(), model.isUnlocked else { return }
        if WikiFolder.isVault(folder) { use(folder) } else { doubtful = folder }
    }

    private func use(_ folder: URL) {
        doubtful = nil
        guard model.isUnlocked else { return }
        do { try model.wiki.choose(folder) } catch { message = "Roster couldn’t use that folder. Choose your vault’s folder." }
    }

    private func stop() {
        (message, doubtful) = (nil, nil)
        model.wiki.stopUsing()
    }
}
