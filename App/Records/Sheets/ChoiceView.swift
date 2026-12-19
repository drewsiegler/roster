import SwiftUI

/// Chooses one thing from a short list. Arrow keys choose, Return sets it and Esc cancels.
struct ChoiceView<Choice: Hashable>: View {
    typealias Option = (value: Choice, name: String)

    let title: String
    let options: [Option]
    let heading: String
    /// More options, under the heading.
    let more: [Option]
    let onSet: (Choice) -> Void
    /// Nil until something is chosen.
    @State private var choice: Choice?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    init(
        title: String, options: [Option], heading: String = "", more: [Option] = [], current: Choice?,
        onSet: @escaping (Choice) -> Void
    ) {
        self.title = title
        self.options = options
        self.heading = heading
        self.more = more
        self.onSet = onSet
        _choice = State(initialValue: current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            List(selection: $choice) {
                rows(options)
                if !more.isEmpty { Section(heading) { rows(more) } }
            }
            .listStyle(.bordered)
            .frame(height: more.isEmpty ? 170 : 320)
            .focused($isFocused)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set", action: set).keyboardShortcut(.defaultAction).disabled(choice == nil)
            }
        }
        .padding(20)
        .frame(width: 320)
        .onAppear { isFocused = true }
    }

    private func rows(_ options: [Option]) -> some View {
        ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
    }

    private func set() {
        guard let choice else { return }
        dismiss()
        onSet(choice)
    }
}
