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
                if let id = records.spectrumIssueID { SpectrumView(records: records).id(id) } else { RecordListView(records: records) }
            }
                .navigationSplitViewColumnWidth(min: 320, ideal: 720)
                .navigationTitle(records.section.title)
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
        .showsProblems(of: records, if: records.sheet == nil)
        .background(WindowUndo(records: records))
        // A spreadsheet or contact cards dropped anywhere on the window are imported.
        .dropDestination(for: URL.self) { urls, _ in
            guard model.canAskInMainWindow else { return false }
            Task { await records.startImport(urls) }
            return true
        }
    }

    @ViewBuilder private var warnings: some View {
        if model.vault.keychainSaveFailed {
            warning("Roster couldn't save its key in the Keychain, so next time you'll need your recovery key. Check that your Mac has a login password.")
        }
        if let failure = model.settings.lastBackupFailure { warning(failure.warning) }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
        .fixedSize(horizontal: false, vertical: true)
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
