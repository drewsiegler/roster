import SwiftUI

/// Asks before deleting something. Return and Esc both cancel.
struct ConfirmationView<Details: View>: View {
    let title: String
    /// What the button that goes ahead says.
    let action: String
    let onConfirm: () -> Void
    @ViewBuilder let details: Details
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
            details.fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(action, role: .destructive) {
                    dismiss()
                    onConfirm()
                }
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 380)
        .onExitCommand { dismiss() }
    }
}
