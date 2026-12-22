import Foundation
import RosterKit

/// The columns Drew adds. `fields` has every kind's.
extension RecordsModel {
    func fields(of kind: RecordKind) -> [CustomField] { fields.filter { $0.kind == kind } }

    func field(_ id: String) -> CustomField? { fields.first { $0.id == id } }

    /// What a column's header says. Drew's names can be private, so this never goes in the menu bar.
    func title(of column: ColumnID) -> String {
        switch column {
        case .field(let field): field.title
        case .custom(let id): field(id)?.name ?? ""
        case .stance(let id): issue(id)?.stanceTitle ?? ""
        }
    }

    // MARK: Values

    /// - Parameter value: The way it's stored. Nil clears it.
    func setValue(_ value: String?, of field: CustomField, for ids: [String]) {
        change(Self.columnChange) { try fieldRepository.set(value, of: field.id, for: ids) }
    }

    /// Undo never says which column, because the menu bar can't be hidden from a screen share.
    static let columnChange = "Column Change"

    // MARK: Columns

    func isShown(_ field: CustomField) -> Bool { isShown(.custom(field.id), in: field.kind) }
    func setShown(_ isShown: Bool, _ field: CustomField) { setShown(isShown, .custom(field.id), in: field.kind) }

    /// The kind that a new column would be for.
    private var columnKind: RecordKind {
        if case .kind(let kind) = section { kind } else { detail?.kind ?? .person }
    }

    func askForNewColumn() {
        saveDrafts()
        sheet = .newColumn(ColumnDraft(kind: columnKind))
    }

    func askToEditColumns() {
        saveDrafts()
        sheet = .editColumns(ColumnsModel(kind: columnKind))
    }

    /// Adds a column, or changes one.
    ///
    /// - Parameter losingChoices: True once Drew has agreed to `draft.losing`.
    /// - Returns: False if something has to be put right or agreed to first. The draft says what.
    func save(_ draft: ColumnDraft, losingChoices: Bool = false) -> Bool {
        guard !isClosed else { return false }
        saveDrafts()
        draft.losing = nil
        do {
            let field = draft.isNew ? try fieldRepository.add(draft.field) : try fieldRepository.save(draft.field, losingChoices: losingChoices)
            fieldsChanged()
            if draft.isNew {
                setShown(true, field)
                if section == .kind(field.kind) { columnToReveal = .custom(field.id) }
            }
            return true
        } catch FieldError.losesChoices(let choices, let count) {
            draft.losing = .init(choices: choices, count: count)
        } catch {
            draft.complaint = Self.complaint(error, draft.kind)
        }
        return false
    }

    private static func complaint(_ error: any Error, _ kind: RecordKind) -> String {
        switch error as? FieldError {
        case .emptyName: "A column needs a name."
        case .nameTaken: "\(kind.plural) already have a column with that name. Choose a different one."
        case .noChoices: "Add at least one choice."
        case .choiceTaken: "Two choices have the same name. Change one of them."
        case .doesNotApply, .typeCannotChange: "That column has changed. Close this and try again."
        case .losesChoices, .notANumber, .notADate, .invalidValue, nil: Problem.saving
        }
    }

    func moveColumn(_ id: String, by step: Int) {
        guard !isClosed else { return }
        attempt(Problem.saving) { try fieldRepository.move(id, by: step) }
        fieldsChanged()
    }

    /// Asks first if anything is in it.
    func askToDeleteColumn(_ field: CustomField, in columns: ColumnsModel) {
        guard !isClosed else { return }
        saveDrafts()
        attempt(Problem.reading) { columns.question = .delete(field, count: try fieldRepository.countUsing(field.id)) }
    }

    func deleteColumn(_ id: String) {
        changeForever { try fieldRepository.delete(id) }
        fieldsChanged()
    }
}
