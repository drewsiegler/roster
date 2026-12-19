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
            // Above the table only. Over the whole window they would cover the top of the sidebar.
            VStack(spacing: 0) {
                warnings
                RecordListView(records: records)
            }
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

    @ViewBuilder private var warnings: some View {
        if model.vault.keychainSaveFailed {
            warning("Roster couldn't save its key in the Keychain, so next time you'll need your recovery key. Check that your Mac has a login password.")
        }
        if model.settings.lastBackupFailed {
            warning("Roster's last backup didn't work. Check that your Mac has free space, then choose Back Up Now in Roster → Settings → Backups.")
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
        .fixedSize(horizontal: false, vertical: true)
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
