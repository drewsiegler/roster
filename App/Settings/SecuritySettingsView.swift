import RosterKit
import SwiftUI

struct SecuritySettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var revealed: RevealedKey?
    @State private var message: String?

    private struct RevealedKey: Identifiable {
        let id = UUID()
        let recoveryKey: RecoveryKey
    }

    var body: some View {
        Form {
            Picker("Lock when idle for", selection: Binding(get: { model.settings.idleMinutes }, set: model.setIdleMinutes)) {
                ForEach(AppSettings.idleMinuteChoices, id: \.self) { minutes in
                    Text(minutes == 1 ? "1 minute" : "\(minutes) minutes").tag(minutes)
                }
            }
            Toggle(isOn: Binding(get: { model.settings.hidesFromScreenSharing }, set: model.setHidesFromScreenSharing)) {
                Text("Hide Roster from screen sharing")
                Text("Roster’s windows are also blank in recordings and in your own screenshots.")
            }
            LabeledContent("Recovery key") {
                Button("Show Recovery Key…", action: reveal)
            }
            if let message {
                Text(message).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(item: $revealed) { revealed in
            VStack(alignment: .leading, spacing: 16) {
                // The sheet can outlast its window for a moment, so it checks for itself.
                if model.isUnlocked {
                    Text("Your recovery key").font(.title2.bold())
                    RecoveryKeyGrid(recoveryKey: revealed.recoveryKey)
                }
                HStack {
                    Spacer()
                    Button("Done") { self.revealed = nil }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
            .background(ScreenShareProtected(protection: model.protection))
            .environment(model)
        }
        .onChange(of: model.isUnlocked) { revealed = nil }
    }

    private func reveal() {
        message = nil
        Task {
            do {
                revealed = RevealedKey(recoveryKey: try await model.vault.revealRecoveryKey(reason: "show your recovery key"))
            } catch KeyStoreError.canceled, VaultError.notUnlocked {
                // Drew closed the prompt, or Roster locked.
            } catch KeyStoreError.notFound {
                message = "The key isn’t in the Keychain. Lock Roster and unlock it with your recovery key to put it back."
            } catch {
                message = "Roster couldn’t read the key from the Keychain. Try again."
            }
        }
    }
}
