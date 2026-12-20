import RosterKit
import SwiftUI

struct ListSettingsView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var isFocused: Bool

    var body: some View {
        // Drew's names for the levels are private (M5).
        if let records = model.records, let level = records.coldLevel {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("People at")
                        KeyboardPicker(
                            title: "Level", selection: choice(\.minimumRank, level.rank),
                            choices: (records.levels[.person] ?? []).map { ($0.rank, $0.name) })
                            .fixedSize()
                            .focused($isFocused)
                        Text("or above, with no contact in")
                        KeyboardPicker(
                            title: "Days", selection: choice(\.days, model.settings.goingCold.days),
                            choices: GoingCold.dayChoices.map { ($0, "\($0) days") })
                            .fixedSize()
                    }
                } header: {
                    Text("Going Cold")
                } footer: {
                    Text("People who were never contacted are in the list too. A note doesn’t count as contact.")
                }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            .onAppear { isFocused = true }
        }
    }

    private func choice(_ number: WritableKeyPath<GoingCold, Int>, _ current: Int) -> Binding<Int> {
        Binding { current } set: {
            var goingCold = model.settings.goingCold
            goingCold[keyPath: number] = $0
            model.setGoingCold(goingCold)
        }
    }
}
