import RosterKit
import SwiftUI

/// File → Import CSV… and Import vCards…: matching the columns or choosing how to link companies, checking the rows,
/// saving, and what happened.
struct ImportView: View {
    let records: RecordsModel
    @Bindable var model: ImportModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.step {
            case .matching where model.isCards: CardsStartView(model: model)
            case .matching: ColumnMatchingView(model: model)
            case .previewing: ImportPreviewView(model: model)
            case .importing: saving
            case .done: done
            }
            if let complaint = model.complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            buttons
        }
        .padding(20)
        .frame(width: 640)
        .interactiveDismissDisabled(model.step == .importing)
    }

    private var saving: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Importing…").font(.headline)
            ProgressView(value: model.progress)
            Text("Nothing is saved until it’s done. Stop saves nothing.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.addedText).font(.headline)
            if model.addedLookalikes > 0 {
                Text("\(model.addedLookalikes.formatted()) of them \(model.addedLookalikes == 1 ? "looks" : "look") like someone in Roster or earlier in the \(model.fileCount == 1 ? "file" : "files"). Nothing was merged. To merge them, click Find Duplicates… below.")
            }
            Text("\(model.unencryptedText) If \(model.fileCount == 1 ? "it has" : "they have") people’s details, delete \(model.fileCount == 1 ? "it" : "them") or keep \(model.fileCount == 1 ? "it" : "them") somewhere safe.")
            Text("To take the import back, choose Edit → Undo Import.").foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            switch model.step {
            case .matching:
                if model.isWorking {
                    ProgressView().controlSize(.small)
                    Text(model.isCards ? "Comparing the cards…" : "Comparing the rows…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Next") { Task { await model.showPreview() } }.keyboardShortcut(.defaultAction).disabled(model.isWorking)
            case .previewing:
                Button("Back") { model.back() }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(model.importTitle) { records.runImport(model) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.preview.toCreate == 0)
            case .importing:
                Spacer()
                Button("Stop", role: .cancel) { model.stopSaving() }.keyboardShortcut(.cancelAction)
            case .done:
                if model.addedLookalikes > 0 { Button("Find Duplicates…") { records.findDuplicates(after: model) } }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}
