import RosterKit
import SwiftUI

/// Links the selected records to another one.
struct LinkView: View {
    let records: RecordsModel
    @Bindable var linking: Linking
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(linking.title).font(.headline).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if let detail = linking.targetDetail { Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            }
            if linking.target == nil {
                RecordFinder(search: linking.search, onChoose: linking.choose) { dismiss() }
            } else {
                details
            }
            HStack {
                if linking.target != nil {
                    Button("Choose Another…") { linking.chooseAgain() }.keyboardShortcut("[").help("Back (⌘[)")
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if linking.target == nil {
                    Button("Choose") { if let choice = linking.search.choice { linking.choose(choice) } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(linking.search.choice == nil)
                } else {
                    Button("Link", action: link)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!linking.canLink)
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func link() {
        if linking.canLink, records.link(linking) { dismiss() }
    }

    @ViewBuilder private var details: some View {
        if !linking.labels.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(linking.labels, id: \.self) { label in
                    Button { linking.label = label } label: {
                        Text(label.text).frame(maxWidth: .infinity, alignment: .leading).highlighted(label == linking.label)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(label == linking.label ? .isSelected : [])
                }
            }
            .padding(6)
            .listBox()
            LinkFields(draft: $linking.draft, keys: .init(onMove: linking.moveLabel, onReturn: link) { dismiss() })
        }
        if let text = linking.complaint ?? linking.note {
            Text(text)
                .foregroundStyle(linking.complaint == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
