import RosterKit
import SwiftUI

/// What each column of the file becomes. Roster's guess is chosen already.
struct ColumnMatchingView: View {
    @Bindable var model: ImportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Match the Columns").font(.headline)
                Spacer()
                Text("Import as")
                KeyboardPicker(title: "Import as", selection: $model.kind, choices: RecordKind.allCases.map { ($0, $0.plural) }).fixedSize()
            }
            Text("The file has \(model.rowCount.formatted()) \(model.rowCount == 1 ? "row" : "rows"). Choose what each column becomes. Nothing is saved until you import.")
                .foregroundStyle(.secondary)
            KeyboardToggle("The first row has headings", isOn: $model.hasHeadings).disabled(!model.canHaveHeadings)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("Column").bold()
                        Text("First value").bold()
                        Text("Becomes").bold()
                    }
                    ForEach(model.headings.indices, id: \.self) { index in
                        GridRow {
                            Text(model.columnName(index)).lineLimit(1).frame(maxWidth: 160, alignment: .leading)
                            Text(index < model.samples.count ? model.samples[index] : "").lineLimit(1).foregroundStyle(.secondary)
                                .frame(maxWidth: 200, alignment: .leading)
                            KeyboardPicker(title: model.columnName(index), selection: target(index), choices: model.choices).frame(width: 220)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 200, maxHeight: 360)
        }
        // The rows are compared with what's chosen when Next is pressed.
        .disabled(model.isWorking)
    }

    /// Locking empties the columns while this may still show.
    private func target(_ index: Int) -> Binding<ImportTarget> {
        Binding {
            index < model.targets.count ? model.targets[index] : .ignore
        } set: {
            if index < model.targets.count { model.targets[index] = $0 }
        }
    }
}
