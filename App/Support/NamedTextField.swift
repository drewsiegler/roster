import SwiftUI

/// A text field that tells VoiceOver its name. SwiftUI's own only passes on the prompt, and nothing at all once something
/// is typed. Use this for every text field (`WordingTests` checks).
struct NamedTextField: View {
    let title: String
    @Binding var text: String
    let prompt: Text?
    let axis: Axis
    /// False for a field in a form that has no title in front. There, SwiftUI would say the title and then the name.
    let showsTitle: Bool

    init(_ title: String, text: Binding<String>, prompt: Text? = nil, axis: Axis = .horizontal, showsTitle: Bool = true) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.axis = axis
        self.showsTitle = showsTitle
    }

    var body: some View {
        TextField(showsTitle ? title : "", text: $text, prompt: showsTitle ? prompt : prompt ?? Text(title), axis: axis)
            .accessibilityLabel(title)
    }
}
