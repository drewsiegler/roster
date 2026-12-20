import Foundation
import Observation
import RosterKit

/// A column that Drew is making or changing. Whatever closes its sheet calls `forget()`.
@MainActor
@Observable
final class ColumnDraft {
    /// What taking out a choice would take off records.
    struct Loss: Equatable {
        var choices: [String]
        var count: Int
    }

    let id: String
    let isNew: Bool
    /// What it can be. Most types can't change once there may be something in the column.
    let types: [FieldType]
    var kind: RecordKind {
        didSet { complaint = nil }
    }
    var name: String {
        didSet { if name != oldValue { complaint = nil } }
    }
    var type: FieldType {
        didSet {
            complaint = nil
            if type.hasChoices, choices.isEmpty { choices = [.init(name: "")] }
        }
    }
    /// There's always at least one line to type in. Blank ones aren't saved.
    var choices: [CustomField.Choice] {
        didSet { if choices != oldValue { complaint = nil } }
    }
    /// The ID of the choice that the cursor is in, or was in last.
    var currentChoice: String?
    /// Goes up when the cursor should go to the current choice.
    private(set) var cursorRequests = 0
    /// What's wrong, until something changes.
    var complaint: String?
    /// Set while asking whether used choices can go.
    var losing: Loss?

    init(kind: RecordKind) {
        id = UUID().uuidString
        isNew = true
        types = FieldType.allCases
        self.kind = kind
        name = ""
        type = .text
        choices = []
    }

    init(_ field: CustomField) {
        id = field.id
        isNew = false
        types = FieldType.allCases.filter(field.type.canBecome)
        kind = field.kind
        name = field.name
        type = field.type
        choices = field.choices
    }

    var field: CustomField { CustomField(id: id, kind: kind, name: name, type: type, choices: type.hasChoices ? choices : []) }

    // MARK: Choices

    private var currentIndex: Int? { choices.firstIndex { $0.id == currentChoice } }

    /// Adds one under the current choice, or at the end.
    @discardableResult
    func addChoice() -> String {
        let choice = CustomField.Choice(name: "")
        choices.insert(choice, at: currentIndex.map { $0 + 1 } ?? choices.count)
        moveCursor(to: choice.id)
        return choice.id
    }

    func removeChoice() {
        guard let index = currentIndex else { return }
        choices.remove(at: index)
        if choices.isEmpty { choices = [.init(name: "")] }
        moveCursor(to: choices[min(index, choices.count - 1)].id)
    }

    func canMoveChoice(by step: Int) -> Bool { currentIndex.map { choices.indices.contains($0 + step) } ?? false }

    func moveChoice(by step: Int) {
        guard let index = currentIndex, canMoveChoice(by: step) else { return }
        choices.swapAt(index, index + step)
        moveCursor(to: choices[index + step].id)
    }

    private func moveCursor(to id: String) {
        currentChoice = id
        cursorRequests += 1
    }

    /// Lets go of the names. The window can outlast its sheet.
    func forget() {
        name = ""
        choices = []
        losing = nil
        complaint = nil
        currentChoice = nil
    }
}

extension ColumnDraft: Equatable {
    nonisolated static func == (a: ColumnDraft, b: ColumnDraft) -> Bool { a === b }
}
