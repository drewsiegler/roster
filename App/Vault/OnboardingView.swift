import RosterKit
import SwiftUI

/// First launch: make the key, show the recovery key, and check that Drew saved it.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirming = false
    @State private var confirmation = ""
    @State private var message: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let recoveryKey = model.vault.pendingRecoveryKey {
                if isConfirming { confirm } else { save(recoveryKey) }
            } else {
                welcome
            }
            if let message {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .frame(maxWidth: 530)
        .padding(40)
        .onChange(of: model.vault.pendingRecoveryKey == nil) {
            isConfirming = false
            confirmation = ""
            message = nil
        }
    }

    @ViewBuilder private var welcome: some View {
        Text("Welcome to Roster").font(.largeTitle.bold())
        VStack(alignment: .leading, spacing: 10) {
            point("Everything you add is encrypted, and Touch ID opens it.", "lock")
            point("Roster can’t go online. There’s no account, and no copy in the cloud.", "network.slash")
            point("You’ll save a recovery key next. It’s the only spare key, and nobody can replace it for you.", "key")
        }
        if model.vault.onboardingWasInterrupted {
            Label(
                "Roster locked before setup was finished, so you’ll get a new recovery key. If you saved the last one, delete it.",
                systemImage: "info.circle")
        }
        let hasBackups = !model.vault.backups.list().isEmpty
        if hasBackups {
            Label(
                "Roster’s data file is missing, but there are backups on this Mac. Restore one to get your records back. If you continue instead, Roster moves them to its Set Aside folder, and only your old recovery key opens them.",
                systemImage: "exclamationmark.triangle")
        }
        HStack {
            // Return mustn't start over when there are records to get back.
            Button("Restore from Backup…") { Task { await model.restore.start() } }.keyboardShortcut(hasBackups ? .defaultAction : nil)
            Spacer()
            Button("Continue", action: begin).keyboardShortcut(hasBackups ? nil : .defaultAction)
        }
    }

    private func point(_ text: String, _ symbol: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 22)
        }
    }

    @ViewBuilder private func save(_ recoveryKey: RecoveryKey) -> some View {
        Text("Save your recovery key").font(.title.bold())
        Text("If this Mac’s Keychain is reset, or you move to a new Mac, only this key opens your records and your backups.")
        RecoveryKeyGrid(recoveryKey: recoveryKey)
        VStack(alignment: .leading, spacing: 10) {
            point("Keep it in your password manager, or on paper somewhere safe.", "checkmark.circle")
            point("Don’t keep it only on this Mac, and don’t take a photo or a screenshot of it. Photos often sync to other places.", "xmark.circle")
        }
        HStack {
            Spacer()
            Button("I’ve Saved It") {
                isConfirming = true
                isFocused = true
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private var confirm: some View {
        Text("Check your saved key").font(.title.bold())
        Text("Open the key you saved and type its last two groups.")
        NamedTextField("Last two groups", text: $confirmation, prompt: Text("XXXX-XXXX"))
            .font(.title3.monospaced())
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(maxWidth: 200)
            .focused($isFocused)
            .onAppear { isFocused = true }
        HStack {
            Button("Show the Key Again") {
                isConfirming = false
                message = nil
            }
            Spacer()
            Button("Finish", action: finish)
                .keyboardShortcut(.defaultAction)
                .disabled(confirmation.isEmpty)
        }
    }

    private func begin() {
        do {
            try model.vault.beginOnboarding()
        } catch {
            message = "Roster couldn’t start setup. Quit Roster and open it again."
        }
    }

    private func finish() {
        do {
            try model.finishOnboarding(confirmation: confirmation)
        } catch VaultError.notConfirmed {
            message = "That doesn’t match. Check the last two groups of the key you saved."
        } catch {
            message = "Roster couldn’t create its data file. Check that your Mac has free space, then try again."
        }
    }
}
