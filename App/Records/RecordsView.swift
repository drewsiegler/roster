import RosterKit
import SwiftUI

/// The main window while Roster is unlocked: sidebar, table and the selected record.
struct RecordsView: View {
    @Bindable var records: RecordsModel
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationSplitView {
            SidebarView(records: records)
                .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 320)
        } content: {
            RecordListView(records: records)
                .navigationSplitViewColumnWidth(min: 320, ideal: 720)
                .navigationTitle(title)
                .toolbar {
                    Button("New Record", systemImage: "plus") { records.newRecord() }
                        .help("New Record (⌘N)")
                }
        } detail: {
            DetailView(records: records)
                .navigationSplitViewColumnWidth(min: 280, ideal: 340)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if model.vault.keychainSaveFailed {
                    warning("Roster couldn't save its key in the Keychain, so next time you'll need your recovery key. Check that your Mac has a login password.")
                }
                if model.settings.lastBackupFailed {
                    warning("Roster's last backup didn't work. Check that your Mac has free space, then choose Back Up Now in Roster → Settings → Backups.")
                }
            }
        }
        .sheet(item: $records.sheet) {
            SheetView(sheet: $0, records: records)
                .background(ScreenShareProtected(protection: model.protection))
        }
        .alert("Something went wrong", isPresented: hasProblem, presenting: records.problem) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }

    /// Never a tag's name. The title also shows in the Window menu, which screen-share protection can't hide.
    private var title: String {
        switch records.section {
        case .kind(let kind): kind.plural
        case .archive: "Archive"
        case .tag: "Tagged Records"
        }
    }

    private var hasProblem: Binding<Bool> {
        Binding { records.problem != nil } set: { if !$0 { records.problem = nil } }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
