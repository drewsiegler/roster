import SwiftUI

/// File → Export List as CSV…, Export vCards… and Export Everything as JSON…: a warning that the file isn't encrypted, then Touch ID and
/// where to save it.
struct ExportView: View {
    let records: RecordsModel
    @Bindable var model: ExportModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.step {
            case .asking: asking
            case .exporting: exporting
            case .done: done
            }
            if let complaint = model.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            buttons
        }
        .padding(20)
        .frame(width: 480)
        .interactiveDismissDisabled(model.step == .exporting)
    }

    private var asking: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.title).font(.headline)
            Text(model.contentsText)
            if model.content == .cards { notes }
            Text("The file isn’t encrypted. Anyone who can open it can read it, and macOS may copy it to iCloud or a backup drive. Keep it somewhere safe, and delete it when you’re done.")
            Text("Roster asks for Touch ID first.").foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 4) {
            KeyboardToggle("Include notes", isOn: $model.includesNotes).disabled(model.isWorking)
            if model.includesNotes {
                Text("Notes can be private, and a merge or an import may have added old values to them. Anyone you give the file to can read them.").foregroundStyle(.secondary)
            }
        }
    }

    private var exporting: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text("Exporting…")
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.doneText).font(.headline)
            Text("The file isn’t encrypted. Delete it when you’re done with it.")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            Spacer()
            switch model.step {
            case .asking:
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Export…") { records.runExport(model) }.keyboardShortcut(.defaultAction).disabled(model.isWorking)
            case .exporting:
                EmptyView()
            case .done:
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}
