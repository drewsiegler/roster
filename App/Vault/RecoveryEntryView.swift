import RosterKit
import SwiftUI

/// Opens the database with a typed or pasted recovery key.
struct RecoveryEntryView: View {
    /// Goes back to the lock screen. Nil when there's no key in the Keychain to go back to.
    let onCancel: (() -> Void)?

    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var message: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Enter your recovery key").font(.title2.bold())
            Text(onCancel == nil
                ? "Roster's key isn't in this Mac's Keychain. Your recovery key opens your records and puts the key back."
                : "Your recovery key is the one you saved when you set up Roster.")
                .foregroundStyle(.secondary)
            TextField("Recovery key", text: $text, prompt: Text("14 groups of 4 characters"), axis: .vertical)
                .font(.body.monospaced())
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit(unlock)
            if let message {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            HStack {
                Spacer()
                if let onCancel {
                    Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                }
                Button("Unlock", action: unlock)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.isEmpty)
            }
        }
        .frame(maxWidth: 460)
        .padding(40)
        .onAppear { isFocused = true }
    }

    private func unlock() {
        do {
            try model.vault.recover(with: text)
        } catch {
            message = Self.message(for: error)
        }
    }

    static func message(for error: any Error) -> String {
        switch error {
        case RecoveryKey.ParseError.wrongLength:
            "That isn't the whole key. It has 14 groups of 4 characters."
        case RecoveryKey.ParseError.invalidCharacter:
            "That has a character recovery keys don't use. Check it and try again."
        case RecoveryKey.ParseError.checksumMismatch:
            "There's a typo somewhere. Check it against the key you saved."
        case VaultError.wrongRecoveryKey:
            "That's a recovery key, but not the one for these records. Look for another saved key."
        default:
            "Roster couldn't open your records. Quit Roster and try again."
        }
    }
}
