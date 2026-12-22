import RosterKit
import SwiftUI

/// The rows, each created or skipped. The ones that look like someone come first. Nothing merges here.
struct ImportPreviewView: View {
    @Bindable var model: ImportModel
    @FocusState private var isInList: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.isCards ? "Check the Cards" : "Check the Rows").font(.headline)
            Text(model.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            // The list and the buttons have to stay on the screen.
            if model.ambiguousNames.count > 4 {
                Text("\(model.ambiguousNames.count.formatted()) names match more than one record. Choose which to link to:")
                // The last one that shows is cut in half, so it's clear that there are more.
                ScrollView { ambiguousNames.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 122)
            } else if !model.ambiguousNames.isEmpty {
                ambiguousNames
            }
            List(model.preview.rows, selection: $model.selection) { row in
                HStack {
                    Text(row.record.name).lineLimit(1).truncationMode(.tail)
                    Spacer()
                    if let text = model.lookalikeText(of: row) { Text(text).foregroundStyle(.secondary).lineLimit(1) }
                    Text(row.isSkipped ? "Skip" : "Create").foregroundStyle(row.isSkipped ? .secondary : .primary).frame(width: 52, alignment: .trailing)
                }
            }
            .frame(minHeight: 240)
            .focused($isInList)
            .onKeyPress(.space) {
                model.toggleSelected()
                return .handled
            }
            HStack {
                Button("Create or Skip") { model.toggleSelected() }.disabled(model.selection.isEmpty)
                Button("Skip All That Look Alike") { model.skipLookalikes() }.disabled(model.preview.lookalikes == 0)
                Spacer()
                Text("Tag everyone:")
                NamedTextField("Tag everyone", text: $model.tag, prompt: Text("Optional"))
                    .labelsHidden()
                    .frame(width: 160)
                    .autocorrectionDisabled()
                    .writingToolsBehavior(.disabled)
            }
        }
        .task { await placeCursor() }
    }

    private var ambiguousNames: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.ambiguousNames, id: \.self) { name in
                if let matches = model.preview.ambiguous[name], let first = matches.first {
                    HStack {
                        Text("\(matches.count) \(name.kind.plural.lowercased()) are named “\(name.name)”. Link to:")
                        KeyboardPicker(title: "Link to", selection: chosen(name, or: first.id), choices: matches.map { ($0.id, label($0)) }).fixedSize()
                    }
                }
            }
        }
    }

    /// The list may not be there yet when this first asks for the keyboard, so it asks until it has it.
    private func placeCursor() async {
        for _ in 1...20 where !isInList && !Task.isCancelled {
            isInList = true
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func label(_ match: RecordMatch) -> String { match.detail.map { "\(match.name), \($0)" } ?? match.name }

    /// The oldest, unless Drew chose another.
    private func chosen(_ name: ImportPreview.LinkedName, or first: String) -> Binding<String> {
        Binding { model.preview.chosen[name] ?? first } set: { model.preview.chosen[name] = $0 }
    }
}
