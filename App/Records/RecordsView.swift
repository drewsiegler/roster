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
            if model.vault.keychainSaveFailed { keychainWarning }
        }
        .sheet(isPresented: $records.isPickingKind) {
            KindPickerView(records: records)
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

    private var keychainWarning: some View {
        Label(
            "Roster couldn't save its key in the Keychain, so next time you'll need your recovery key. Check that your Mac has a login password.",
            systemImage: "exclamationmark.triangle"
        )
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
