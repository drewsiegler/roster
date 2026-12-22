import RosterKit
import SwiftUI

/// Shows a recovery key, with a button that copies it safely. The text can't be selected, so that's the only way to copy it.
struct RecoveryKeyGrid: View {
    let recoveryKey: RecoveryKey
    @Environment(AppModel.self) private var model
    @State private var hasCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64)), count: 7), spacing: 10) {
                ForEach(Array(recoveryKey.groups.enumerated()), id: \.offset) { index, group in
                    Text(group)
                        .font(.title3.monospaced())
                        .accessibilityLabel("Group \(index + 1): \(group.map(String.init).joined(separator: " "))")
                }
            }
            .padding(14)
            .background(.quaternary, in: .rect(cornerRadius: 10))
            HStack {
                Button("Copy", systemImage: "doc.on.doc") {
                    model.secretPasteboard.copy(recoveryKey.formatted)
                    hasCopied = true
                }
                Text(hasCopied
                    ? "Copied. It’s cleared from the clipboard after 90 seconds."
                    : "The copy stays on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
