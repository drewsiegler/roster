import SwiftUI

/// The main window.
struct MainView: View {
    var body: some View {
        if AppEnvironment.isRunningTests {
            Text("Running tests")
        } else {
            VaultView()
        }
    }
}

/// What the main window shows. Records are there only while the vault is unlocked.
struct VaultView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.vault.state {
            case .onboarding: OnboardingView()
            case .locked: LockScreenView()
            case .recovery: RecoveryEntryView(onCancel: nil)
            case .unlocked:
                // A restore swaps the records while this is on screen. Without the ID, the table would keep the old ones.
                if let records = model.records { RecordsView(records: records).id(records.id) }
            }
        }
        .sheet(isPresented: Binding { model.restore.step != nil } set: { if !$0 { model.restore.cancel() } }) {
            RestoreView(restore: model.restore)
                .background(ScreenShareProtected(protection: model.protection))
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 440, maxHeight: .infinity)
    }
}
