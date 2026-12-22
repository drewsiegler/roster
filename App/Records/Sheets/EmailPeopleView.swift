import RosterKit
import SwiftUI

/// Everyone an email was from or to who Roster can't place by itself. Drew chooses who to add.
struct EmailPeopleView: View {
    let logging: Logging
    @State private var height: CGFloat = 60

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(logging.sharing, id: \.address) { shared in
                    VStack(alignment: .leading, spacing: 4) {
                        caption("More than one record has \(shared.address). Add whoever it was:")
                        ForEach(shared.chips) { chip in
                            row(chip.name, chip.detail) { logging.add(chip) }
                        }
                    }
                }
                if !logging.strangers.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        caption("Not in Roster. Add anyone you want to keep:")
                        ForEach(logging.strangers, id: \.address) { stranger in
                            row(stranger.name ?? stranger.address, stranger.name == nil ? nil : stranger.address) { logging.add(stranger) }
                        }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // An email can be to a hundred people, and the sheet still has to fit on a laptop's screen.
        .frame(height: min(height, 130))
        .listBox()
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ name: String, _ detail: String?, onAdd: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).lineLimit(1)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 8)
            Button("Add", action: onAdd)
                .controlSize(.small)
                .accessibilityLabel("Add \(name)")
                // Tab reaches it, and Space or Return clicks it, even with Keyboard Navigation off.
                .focusable(interactions: .edit)
                .onKeyPress(keys: [.space, .return]) { press in
                    // ⌘Return saves.
                    guard press.modifiers.isEmpty else { return .ignored }
                    onAdd()
                    return .handled
                }
        }
    }
}
