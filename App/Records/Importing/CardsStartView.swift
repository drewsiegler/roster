import RosterKit
import SwiftUI

/// The first step for contact cards: how many there are, and how people are linked to their companies.
struct CardsStartView: View {
    @Bindable var model: ImportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Contact Cards").font(.headline)
            Text(model.cardsText).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let first = model.orgLabels.first {
                HStack {
                    Text("Link people to their company as")
                    KeyboardPicker(title: "Link people to their company as", selection: label(or: first), choices: model.orgLabels.map { ($0, $0.text) })
                        .fixedSize()
                }
                Text("A job title becomes the role in that link.").foregroundStyle(.secondary)
            } else {
                Text("Each person’s company and job title go in their notes, because every kind of link from people to orgs is hidden.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("A company’s own card becomes an org. Photos and birthdays aren’t imported.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
        // The cards are compared with what's chosen when Next is pressed.
        .disabled(model.isWorking)
    }

    private func label(or first: LinkLabel) -> Binding<LinkLabel> {
        Binding { model.orgLabel ?? first } set: { model.orgLabel = $0 }
    }
}
