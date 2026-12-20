import Foundation
import Observation
import RosterKit

/// Where Drew is in a list of columns. Settings has one and so does the Edit Columns sheet.
@MainActor
@Observable
final class ColumnsModel {
    enum Question: Identifiable, Equatable {
        case edit(ColumnDraft)
        /// - Parameter count: How many records have something in it.
        case delete(CustomField, count: Int)

        var id: String {
            switch self {
            case .edit(let draft): draft.id
            case .delete(let field, _): "delete \(field.id)"
            }
        }
    }

    var kind: RecordKind {
        didSet { if kind != oldValue { selection = nil } }
    }
    /// A column's ID.
    var selection: String?
    var question: Question? {
        didSet { if case .edit(let old) = oldValue, question != oldValue { old.forget() } }
    }

    var draft: ColumnDraft? { if case .edit(let draft) = question { draft } else { nil } }

    init(kind: RecordKind = .person) { self.kind = kind }

    func add() { question = .edit(ColumnDraft(kind: kind)) }
    func edit(_ field: CustomField) { question = .edit(ColumnDraft(field)) }

    func forget() {
        question = nil
        selection = nil
    }
}

extension ColumnsModel: Equatable {
    nonisolated static func == (a: ColumnsModel, b: ColumnsModel) -> Bool { a === b }
}
