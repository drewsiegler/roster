import RosterKit
import SwiftUI

/// Where Drew's Obsidian vault is.
struct ObsidianSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Vault", value: model.wiki.name ?? (model.wiki.isChosen ? "Can’t be read" : "None chosen"))
                HStack {
                    Button(model.wiki.isChosen ? "Choose Another…" : "Choose Vault…") { Task { await choose() } }
                    if model.wiki.isChosen { Button("Stop Using This Vault") { stop() } }
                }
                if let message { Text(message).foregroundStyle(.secondary) }
            } footer: {
                Text("To link a record to a note, choose Records → Link Note. Roster only reads the names of your notes. It never opens or changes one, and nothing in your vault shows what’s linked to it.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choose() async {
        message = nil
        guard let folder = await model.panels.chooseWiki(), model.isUnlocked else { return }
        do { try model.wiki.choose(folder) } catch { message = "Roster couldn’t use that folder. Choose your vault’s folder." }
    }

    private func stop() {
        message = nil
        model.wiki.stopUsing()
    }
}
