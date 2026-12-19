import AppKit
import RosterKit
import SwiftUI

struct LockScreenView: View {
    @Environment(AppModel.self) private var model
    @State private var isPrompting = false
    @State private var hasPromptedByItself = false
    @State private var isUsingRecoveryKey = false
    @State private var message: String?

    var body: some View {
        if isUsingRecoveryKey {
            RecoveryEntryView(onCancel: { isUsingRecoveryKey = false })
        } else {
            VStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("Roster is locked").font(.title2.bold())
                Button("Unlock with Touch ID", systemImage: "touchid", action: unlock)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isPrompting)
                Button("Use Recovery Key…") { isUsingRecoveryKey = true }
                    .buttonStyle(.link)
                    .disabled(isPrompting)
                if let message {
                    Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(40)
            .onAppear(perform: promptByItselfOnce)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                promptByItselfOnce()
            }
        }
    }

    /// Prompts when the screen appears, but only while Roster is in front, and only once per lock.
    /// Closing the prompt makes Roster active again, which would otherwise bring the prompt straight back.
    private func promptByItselfOnce() {
        guard NSApp.isActive, !hasPromptedByItself else { return }
        hasPromptedByItself = true
        unlock()
    }

    private func unlock() {
        guard !isPrompting else { return }
        isPrompting = true
        message = nil
        Task {
            defer { isPrompting = false }
            do {
                try await model.unlock()
            } catch KeyStoreError.canceled {
                // Drew closed the prompt. The button is still there.
            } catch {
                message = "Roster couldn't unlock. Try again, or use your recovery key."
            }
        }
    }
}
