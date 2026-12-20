import SwiftUI

/// A pop-up menu that Tab reaches. The arrow keys change it, and so does typing how a choice starts. macOS skips ordinary
/// ones unless Keyboard Navigation is on in System Settings.
struct KeyboardPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [(value: Value, name: String)]

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(choices, id: \.value) { Text($0.name).tag($0.value) }
        }
        .labelsHidden()
        .focusable(interactions: .edit)
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(characters: .alphanumerics) { jump(to: $0.characters) }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        if let value = choices.map(\.value).moved(from: selection, by: step) { selection = value }
        return .handled
    }

    /// The next one that starts this way, so typing C again goes from Call to Canvass.
    private func jump(to letter: String) -> KeyPress.Result {
        let current = choices.firstIndex { $0.value == selection } ?? 0
        let inOrder = choices[(current + 1)...] + choices[...current]
        guard let match = inOrder.first(where: { $0.name.lowercased().hasPrefix(letter.lowercased()) }) else { return .ignored }
        selection = match.value
        return .handled
    }
}
