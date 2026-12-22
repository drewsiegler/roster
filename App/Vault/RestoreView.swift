import RosterKit
import SwiftUI

/// The sheet that asks `RestoreModel`'s questions.
struct RestoreView: View {
    let restore: RestoreModel
    @State private var recoveryKey = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch restore.step {
            case .checking: checking
            case .needsKey: keyEntry
            case .confirm(let question): confirm(question)
            case .failed(let message): failed(message)
            case nil: EmptyView()
            }
        }
        .padding(20)
        .frame(width: 440)
        .onExitCommand { restore.cancel() }
    }

    @ViewBuilder private var checking: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Checking the backup…")
        }
        buttons {}
    }

    @ViewBuilder private var keyEntry: some View {
        Text("Enter this backup’s recovery key").font(.headline)
        Text("It’s the recovery key you saved for the copy of Roster that made this backup.").foregroundStyle(.secondary)
        NamedTextField("Recovery key", text: $recoveryKey, prompt: Text("14 groups of 4 characters"), axis: .vertical)
            .font(.body.monospaced())
            .lineLimit(2...4)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .writingToolsBehavior(.disabled)
            .focused($isFocused)
            .onSubmit(submit)
            .onAppear { isFocused = true }
        if let message = restore.message {
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
        buttons {
            Button("Continue", action: submit).keyboardShortcut(.defaultAction).disabled(recoveryKey.isEmpty)
        }
    }

    @ViewBuilder private func confirm(_ question: RestoreModel.Question) -> some View {
        Text(question.title).font(.headline).fixedSize(horizontal: false, vertical: true)
        ForEach(question.details, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
        buttons {
            Button("Restore") { restore.confirm() }.keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func failed(_ message: String) -> some View {
        Text("Roster didn’t restore the backup").font(.headline)
        Text(message).fixedSize(horizontal: false, vertical: true)
        HStack {
            Spacer()
            Button("OK") { restore.cancel() }.keyboardShortcut(.defaultAction)
        }
        .padding(.top, 4)
    }

    private func buttons(@ViewBuilder _ action: () -> some View) -> some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { restore.cancel() }.keyboardShortcut(.cancelAction)
            action()
        }
        .padding(.top, 4)
    }

    private func submit() {
        let typed = recoveryKey
        Task { await restore.submit(recoveryKey: typed) }
    }
}
