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
                case .unlocked: if let records = model.records { RecordsView(records: records) }
                }
            }
        }
        .sheet(isPresented: Binding { model.restore.step != nil } set: { if !$0 { model.restore.cancel() } }) {
            RestoreView(restore: model.restore)
                .background(ScreenShareProtected(protection: model.protection))
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 440, maxHeight: .infinity)
    }
}
