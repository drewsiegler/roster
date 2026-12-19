import SwiftUI

/// A checkbox that Tab reaches and Space turns on and off. macOS skips ordinary ones unless Keyboard Navigation is on in
/// System Settings.
struct KeyboardToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .focusable(interactions: .edit)
            .onKeyPress(.space) {
                isOn.toggle()
                return .handled
            }
    }
}
