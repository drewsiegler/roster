import SwiftUI

/// A follow-up's day and note. The buttons are for the mouse, and from the keyboard the day is typed.
struct FollowUpFields: View {
    @Binding var day: String
    @Binding var note: String
    var onReturn: () -> Void = {}

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            GridRow {
                Text("On")
                VStack(alignment: .leading, spacing: 5) {
                    field("Follow-up Day", $day, FollowUpDay.inAWeek.text()).frame(width: 120)
                    HStack(spacing: 6) {
                        ForEach(FollowUpDay.allCases, id: \.self) { choice in Button(choice.rawValue) { day = choice.text() } }
                    }
                    .controlSize(.small)
                }
            }
            GridRow {
                Text("About")
                field("Follow-up Note", $note, "Optional")
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ prompt: String) -> some View {
        NamedTextField(title, text: text, prompt: Text(prompt))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .onSubmit(onReturn)
    }
}
