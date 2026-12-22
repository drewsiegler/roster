import RosterKit
import SwiftUI

/// Adds a level to one of the ladders.
struct AddLevelSheet: View {
    let ladders: LaddersModel
    @State private var name = ""
    @State private var ladder: LaddersModel.Ladder
    /// The rank it goes above. 0 is the bottom.
    @State private var above: Int
    @State private var complaint: String?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    init(ladders: LaddersModel, ladder: LaddersModel.Ladder, above: Int?) {
        self.ladders = ladders
        _ladder = State(initialValue: ladder)
        _above = State(initialValue: above ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Level").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                GridRow {
                    Text("Name")
                    NamedTextField("Name", text: $name, prompt: Text("Like Organizer"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .writingToolsBehavior(.disabled)
                        .focused($isFocused)
                }
                GridRow {
                    Text("Ladder")
                    KeyboardPicker(title: "Ladder", selection: $ladder, choices: LaddersModel.Ladder.all.map { ($0, $0.title) })
                }
                GridRow {
                    Text("Place")
                    KeyboardPicker(title: "Place", selection: $above, choices: places)
                }
            }
            if let complaint { Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    complaint = ladders.add(name, to: ladder, above: above == 0 ? nil : above)
                    if complaint == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { isFocused = true }
        .onChange(of: name) { complaint = nil }
        .onChange(of: ladder) {
            complaint = nil
            above = places[0].value
        }
    }

    /// From the top down, like the ladder.
    private var places: [(value: Int, name: String)] {
        ladders.levels(of: ladder).map { (value: $0.level.rank, name: "Above \($0.level.name)") } + [(value: 0, name: "At the bottom")]
    }
}

/// Removes a level that's in use, and asks where its records go.
struct RemoveLevelSheet: View {
    let ladders: LaddersModel
    let use: LevelUse
    @State private var destination: Int
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    init(ladders: LaddersModel, use: LevelUse) {
        self.ladders = ladders
        self.use = use
        _destination = State(initialValue: ladders.firstDestination(for: use))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remove “\(use.level.name)”?").font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text(use.countText)
                Text("This can’t be undone.").foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(use.count == 1 ? "Move it to" : "Move them to")
                KeyboardPicker(title: "Move to", selection: $destination, choices: ladders.destinations(for: use)).focused($isFocused)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Remove") {
                    dismiss()
                    ladders.remove(use, movingTo: destination == 0 ? nil : destination)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 360)
        .onAppear { isFocused = true }
    }
}
