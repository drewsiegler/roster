import SwiftUI

/// Says that Back Up Now worked. In Settings, the time beside it says so.
struct BackedUpView: View {
    /// When the backup was made.
    let made: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Roster Is Backed Up").font(.headline)
            Text("Last backup: \(made). To see your backups, choose Settings from the Roster menu, then Backups.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onExitCommand { dismiss() }
    }
}
