import SwiftUI

/// The main window. It shows records only while the vault is unlocked.
struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if AppEnvironment.isRunningTests {
                Text("Running tests")
            } else {
                switch model.vault.state {
                case .onboarding: OnboardingView()
                case .locked: LockScreenView()
                case .recovery: RecoveryEntryView(onCancel: nil)
                case .unlocked: UnlockedView()
                }
            }
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 440, maxHeight: .infinity)
    }
}

/// A placeholder until records arrive in M2.
private struct UnlockedView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView(
            "Roster is unlocked",
            systemImage: "lock.open",
            description: Text("There are no records yet.")
        )
        .safeAreaInset(edge: .top) {
            if model.vault.keychainSaveFailed {
                Label(
                    "Roster couldn't save its key in the Keychain, so next time you'll need your recovery key. Check that your Mac has a login password.",
                    systemImage: "exclamationmark.triangle"
                )
                .padding()
            }
        }
    }
}
